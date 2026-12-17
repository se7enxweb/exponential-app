// SPDX-License-Identifier: GPL-2.0-or-later
// The loopback redirect of a desktop sign-in (spec 6, RFC 8252 7.3): listens on 127.0.0.1:<port> for the one
// request the browser sends to /oauth/callback after the site's login, answers it with a short page, and hands the
// target to the app. POSIX sockets, so the same code runs on Haiku (libnetwork) and in the Linux tests.
#ifndef EXP_CORE_LOOPBACK_H
#define EXP_CORE_LOOPBACK_H

#include <string>

namespace expapp {

class LoopbackListener {
public:
	LoopbackListener();
	~LoopbackListener();

	// port 0 picks a free port (tests); the app uses the fixed port of the configuration.
	bool Start(const std::string& host, int port, std::string* error = nullptr);
	int Port() const { return fPort; }
	// Blocks until /oauth/callback is requested, the timeout passes or Stop() is called. The page tells the user to
	// return to the app (pageTitle and pageText are already translated, plain text).
	std::string WaitForCallback(int timeoutMs, const std::string& pageTitle, const std::string& pageText);
	void Stop();

private:
	int fSocket;
	int fPort;
	volatile bool fStopped;
};

} // namespace expapp

#endif
