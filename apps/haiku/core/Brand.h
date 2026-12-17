// SPDX-License-Identifier: GPL-2.0-or-later
// Design tokens on Haiku (spec 11): the app keeps the system's UI colors (panel, document, control, menu colors
// the user chose in Appearance) and uses the brand only as the accent for links, the selection mark and the primary
// action. The accent is shifted in OKLCH lightness until it reaches 4.5:1 against the background it is drawn on.
#ifndef EXP_CORE_BRAND_H
#define EXP_CORE_BRAND_H

#include <cstdint>
#include <string>

namespace expapp {

struct Rgb {
	uint8_t r = 0, g = 0, b = 0;
	bool operator==(const Rgb& other) const { return r == other.r && g == other.g && b == other.b; }
};

bool ParseHexColor(const std::string& text, Rgb& color);
std::string HexColor(const Rgb& color);
double RelativeLuminance(const Rgb& color);
double ContrastRatio(const Rgb& a, const Rgb& b);
bool IsDark(const Rgb& background);

// The color, darkened (on light backgrounds) or lightened (on dark ones) in OKLCH lightness, keeping hue and chroma
// as far as sRGB allows, until it reaches the ratio. ok = false when no lightness reaches it.
Rgb EnsureContrast(const Rgb& color, const Rgb& background, double ratio, bool* ok = nullptr);

// The dark-mode primary of the tokens: each channel c + (255 - c) * 0.45.
Rgb DarkPrimary(const Rgb& primary);

// The accent for a background: the brand primary (dark variant on dark backgrounds), made accessible.
Rgb AccentFor(const std::string& brandPrimary, const Rgb& background, bool highContrast = false);

} // namespace expapp

#endif
