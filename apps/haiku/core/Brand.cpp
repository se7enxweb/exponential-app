// SPDX-License-Identifier: GPL-2.0-or-later
#include "Brand.h"

#include <cctype>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <utility>

namespace expapp {

namespace {

double
ToLinear(double c)
{
	return c <= 0.04045 ? c / 12.92 : std::pow((c + 0.055) / 1.055, 2.4);
}

double
FromLinear(double c)
{
	return c <= 0.0031308 ? c * 12.92 : 1.055 * std::pow(c, 1.0 / 2.4) - 0.055;
}

struct OkLch {
	double l, c, h;
};

OkLch
ToOkLch(const Rgb& color)
{
	double r = ToLinear(color.r / 255.0), g = ToLinear(color.g / 255.0), b = ToLinear(color.b / 255.0);
	double l = std::cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
	double m = std::cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
	double s = std::cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
	double L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s;
	double A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
	double B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
	return {L, std::sqrt(A * A + B * B), std::atan2(B, A)};
}

Rgb
FromOkLch(const OkLch& lch)
{
	double A = lch.c * std::cos(lch.h), B = lch.c * std::sin(lch.h);
	double l = lch.l + 0.3963377774 * A + 0.2158037573 * B;
	double m = lch.l - 0.1055613458 * A - 0.0638541728 * B;
	double s = lch.l - 0.0894841775 * A - 1.2914855480 * B;
	l = l * l * l;
	m = m * m * m;
	s = s * s * s;
	double r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s;
	double g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s;
	double b = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s;
	auto channel = [](double v) {
		double c = FromLinear(std::fmin(1.0, std::fmax(0.0, v)));
		return (uint8_t)std::lround(std::fmin(255.0, std::fmax(0.0, c * 255.0)));
	};
	Rgb color;
	color.r = channel(r);
	color.g = channel(g);
	color.b = channel(b);
	return color;
}

} // namespace

bool
ParseHexColor(const std::string& text, Rgb& color)
{
	std::string hex = text;
	if (!hex.empty() && hex[0] == '#')
		hex.erase(0, 1);
	if (hex.size() == 3)
		hex = std::string() + hex[0] + hex[0] + hex[1] + hex[1] + hex[2] + hex[2];
	if (hex.size() != 6)
		return false;
	for (char c : hex)
		if (!isxdigit((unsigned char)c))
			return false;
	unsigned long value = strtoul(hex.c_str(), nullptr, 16);
	color.r = (uint8_t)(value >> 16);
	color.g = (uint8_t)(value >> 8);
	color.b = (uint8_t)value;
	return true;
}

std::string
HexColor(const Rgb& color)
{
	char buffer[8];
	snprintf(buffer, sizeof(buffer), "#%02X%02X%02X", color.r, color.g, color.b);
	return buffer;
}

double
RelativeLuminance(const Rgb& color)
{
	return 0.2126 * ToLinear(color.r / 255.0) + 0.7152 * ToLinear(color.g / 255.0)
		+ 0.0722 * ToLinear(color.b / 255.0);
}

double
ContrastRatio(const Rgb& a, const Rgb& b)
{
	double la = RelativeLuminance(a), lb = RelativeLuminance(b);
	if (la < lb)
		std::swap(la, lb);
	return (la + 0.05) / (lb + 0.05);
}

bool
IsDark(const Rgb& background)
{
	return RelativeLuminance(background) < 0.18;
}

Rgb
EnsureContrast(const Rgb& color, const Rgb& background, double ratio, bool* ok)
{
	if (ContrastRatio(color, background) >= ratio) {
		if (ok != nullptr)
			*ok = true;
		return color;
	}
	OkLch lch = ToOkLch(color);
	double direction = IsDark(background) ? 1 : -1;
	for (int step = 1; step <= 100; step++) {
		OkLch shifted = lch;
		shifted.l = std::fmin(1.0, std::fmax(0.0, lch.l + direction * step * 0.01));
		// Less chroma toward black and white keeps the color inside sRGB.
		shifted.c = lch.c * std::fmin(1.0, std::fmin(shifted.l, 1.0 - shifted.l) * 4);
		Rgb candidate = FromOkLch(shifted);
		if (ContrastRatio(candidate, background) >= ratio) {
			if (ok != nullptr)
				*ok = true;
			return candidate;
		}
	}
	if (ok != nullptr)
		*ok = false;
	return direction > 0 ? Rgb{255, 255, 255} : Rgb{0, 0, 0};
}

Rgb
DarkPrimary(const Rgb& primary)
{
	auto lift = [](uint8_t c) { return (uint8_t)std::lround(c + (255 - c) * 0.45); };
	return Rgb{lift(primary.r), lift(primary.g), lift(primary.b)};
}

Rgb
AccentFor(const std::string& brandPrimary, const Rgb& background, bool highContrast)
{
	Rgb primary{0xF1, 0x5A, 0x28};
	ParseHexColor(brandPrimary, primary);
	if (IsDark(background))
		primary = DarkPrimary(primary);
	return EnsureContrast(primary, background, highContrast ? 7.0 : 4.5);
}

} // namespace expapp
