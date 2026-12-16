#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 7x and the Exponential contributors
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Extracts the strings of the KDE app (C++ and QML, KI18n calls) into po/exponential-app-kde.pot and merges them into
# every po/<lang>/exponential-app-kde.po. Run after changing UI text; CI fails when the catalogs are not current.
set -euo pipefail
cd "$(dirname "$0")/.."
DOMAIN=exponential-app-kde
mapfile -t files < <(find src -name '*.cpp' -o -name '*.qml' | sort)
xgettext --from-code=UTF-8 -C --kde -ci18n --no-location \
  -ki18n:1 -ki18nc:1c,2 -ki18np:1,2 -ki18ncp:1c,2,3 -kki18n:1 -kki18nc:1c,2 -kki18np:1,2 -kki18ncp:1c,2,3 \
  -kI18N_NOOP:1 -kI18NC_NOOP:1c,2 \
  --package-name="$DOMAIN" --msgid-bugs-address=https://github.com/se7enxweb/exponential-app/issues \
  --copyright-holder="7x and the Exponential contributors" \
  -o "po/$DOMAIN.pot" "${files[@]}"
for po in po/*/"$DOMAIN".po; do
  msgmerge --quiet --update --backup=none --no-fuzzy-matching --no-location "$po" "po/$DOMAIN.pot"
  msgattrib --no-obsolete -o "$po" "$po"
done
echo "PASS: $(grep -c '^msgid' "po/$DOMAIN.pot") strings in po/$DOMAIN.pot"
