// SPDX-License-Identifier: GPL-2.0-or-later
#include "Loopback.h"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

#include <cerrno>
#include <cstring>

#include "Auth.h"

namespace expapp {

namespace {

std::string
Escape(const std::string& text)
{
	std::string out;
	for (char c : text) {
		switch (c) {
			case '<': out += "&lt;"; break;
			case '>': out += "&gt;"; break;
			case '&': out += "&amp;"; break;
			case '"': out += "&quot;"; break;
			default: out += c;
		}
	}
	return out;
}

} // namespace

LoopbackListener::LoopbackListener()
	:
	fSocket(-1),
	fPort(0),
	fStopped(false)
{
}

LoopbackListener::~LoopbackListener()
{
	Stop();
}

bool
LoopbackListener::Start(const std::string& host, int port, std::string* error)
{
	fStopped = false;
	fSocket = socket(AF_INET, SOCK_STREAM, 0);
	if (fSocket < 0) {
		if (error != nullptr)
			*error = strerror(errno);
		return false;
	}
	int yes = 1;
	setsockopt(fSocket, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
	sockaddr_in address;
	memset(&address, 0, sizeof(address));
	address.sin_family = AF_INET;
	address.sin_port = htons((uint16_t)port);
	// Only the loopback address: the redirect must never be reachable from the network.
	if (inet_pton(AF_INET, host.c_str(), &address.sin_addr) != 1 || (ntohl(address.sin_addr.s_addr) >> 24) != 127) {
		if (error != nullptr)
			*error = "not a loopback address: " + host;
		close(fSocket);
		fSocket = -1;
		return false;
	}
	if (bind(fSocket, (sockaddr*)&address, sizeof(address)) != 0 || listen(fSocket, 4) != 0) {
		if (error != nullptr)
			*error = strerror(errno);
		close(fSocket);
		fSocket = -1;
		return false;
	}
	socklen_t length = sizeof(address);
	if (getsockname(fSocket, (sockaddr*)&address, &length) == 0)
		fPort = ntohs(address.sin_port);
	return true;
}

std::string
LoopbackListener::WaitForCallback(int timeoutMs, const std::string& pageTitle, const std::string& pageText)
{
	int waited = 0;
	while (fSocket >= 0 && !fStopped && waited < timeoutMs) {
		fd_set set;
		FD_ZERO(&set);
		FD_SET(fSocket, &set);
		timeval tv;
		tv.tv_sec = 0;
		tv.tv_usec = 250000;
		int ready = select(fSocket + 1, &set, nullptr, nullptr, &tv);
		waited += 250;
		if (ready <= 0)
			continue;
		int client = accept(fSocket, nullptr, nullptr);
		if (client < 0)
			continue;
		std::string request;
		char buffer[4096];
		for (int i = 0; i < 20 && request.find("\r\n\r\n") == std::string::npos && request.size() < 65536; i++) {
			fd_set clientSet;
			FD_ZERO(&clientSet);
			FD_SET(client, &clientSet);
			timeval clientWait;
			clientWait.tv_sec = 0;
			clientWait.tv_usec = 250000;
			if (select(client + 1, &clientSet, nullptr, nullptr, &clientWait) <= 0)
				continue;
			ssize_t got = recv(client, buffer, sizeof(buffer), 0);
			if (got <= 0)
				break;
			request.append(buffer, (size_t)got);
		}
		std::string target = LoopbackRequestTarget(request);
		std::string page;
		std::string status;
		if (target.empty()) {
			status = "404 Not Found";
			page = "<!DOCTYPE html><title>404</title>";
		} else {
			status = "200 OK";
			page = "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>" + Escape(pageTitle)
				+ "</title></head><body><h1>" + Escape(pageTitle) + "</h1><p>" + Escape(pageText)
				+ "</p></body></html>";
		}
		std::string answer = "HTTP/1.1 " + status + "\r\nContent-Type: text/html; charset=utf-8\r\n"
			"Cache-Control: no-store\r\nConnection: close\r\nContent-Length: " + std::to_string(page.size())
			+ "\r\n\r\n" + page;
		send(client, answer.data(), answer.size(), 0);
		close(client);
		if (!target.empty())
			return target;
	}
	return std::string();
}

void
LoopbackListener::Stop()
{
	fStopped = true;
	if (fSocket >= 0) {
		close(fSocket);
		fSocket = -1;
	}
}

} // namespace expapp
