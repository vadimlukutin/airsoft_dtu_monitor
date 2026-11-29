#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

format=${1:-}
if [[ "$format" == --help || "$format" == -h ]]; then
  printf 'Использование: %s [--deb|--rpm|--bundle]\n' "$0"
  exit 0
fi
if [[ $# -ne 1 || ! "$format" =~ ^--(deb|rpm|bundle)$ ]]; then
  printf 'Выбери --deb, --rpm или --bundle.\n' >&2
  exit 2
fi
if [[ "$(uname -s)" != Linux ]]; then
  printf 'Linux-версию нужно собирать в Linux.\n' >&2
  exit 1
fi

case "$(uname -m)" in
  x86_64) flutter_arch=x64; deb_arch=amd64 ;;
  aarch64) flutter_arch=arm64; deb_arch=arm64 ;;
  *) printf 'Поддерживаются x86_64 и aarch64.\n' >&2; exit 1 ;;
esac

case "$format" in
  --deb) command -v dpkg-deb >/dev/null ;;
  --rpm) command -v rpmbuild >/dev/null ;;
esac

version=$(awk '$1 == "version:" {print $2; exit}' pubspec.yaml)
if [[ ! "$version" =~ ^([0-9]+\.[0-9]+\.[0-9]+)\+([1-9][0-9]*)$ ]]; then
  printf 'Ожидается version: X.Y.Z+N в pubspec.yaml.\n' >&2
  exit 1
fi
name=${BASH_REMATCH[1]}
build=${BASH_REMATCH[2]}
flutter_bin=${FLUTTER_BIN:-flutter}
printf 'Проект: DTU Monitor\nВерсия: %s\nБилд: %s\n' "$name" "$build"
"$flutter_bin" build linux --release --build-name="$name" --build-number="$build"

bundle="$PWD/build/linux/$flutter_arch/release/bundle"
test -x "$bundle/airsoft_dtu_monitor"
dist="$PWD/build/dist/linux/v${name}_b${build}"
mkdir -p "$dist"
if [[ "$format" == --bundle ]]; then
  output="$dist/dtu-monitor_${name}_b${build}_${flutter_arch}.tar.gz"
  tar -C "$bundle" -czf "$output" .
  printf 'Готово: %s\n' "$output"
  exit 0
fi

temp=$(mktemp -d)
trap 'rm -rf -- "$temp"' EXIT
stage="$temp/stage"
mkdir -p "$stage/opt/dtu-monitor" "$stage/usr/share/applications" "$stage/usr/share/icons/hicolor/256x256/apps"
cp -a "$bundle/." "$stage/opt/dtu-monitor/"
install -m 644 linux/packaging/dev.vadim.l.airsoft.dtu.monitor.desktop "$stage/usr/share/applications/dev.vadim.l.airsoft.dtu.monitor.desktop"
install -m 644 linux/packaging/dtu-monitor.png "$stage/usr/share/icons/hicolor/256x256/apps/dtu-monitor.png"

if [[ "$format" == --deb ]]; then
  mkdir -p "$stage/DEBIAN"
  cat > "$stage/DEBIAN/control" <<CONTROL
Package: dtu-monitor
Version: ${name}-${build}
Architecture: $deb_arch
Maintainer: DTU Monitor
Depends: bluez, libgtk-3-0t64 | libgtk-3-0, libstdc++6
Description: Bluetooth diagnostics for airsoft DTUs
 Flutter desktop client for diagnostics and settings of airsoft DTUs.
CONTROL
  output="$dist/dtu-monitor_${name}-${build}_${deb_arch}.deb"
  dpkg-deb --root-owner-group --build "$stage" "$output"
  printf 'Готово: %s\n' "$output"
else
  rpm="$temp/rpm"
  mkdir -p "$rpm/SOURCES"
  tar -C "$stage" -czf "$rpm/SOURCES/dtu-monitor.tar.gz" opt usr
  rpmbuild -bb linux/packaging/dtu-monitor.spec \
    --define "_topdir $rpm" --define "dtu_version $name" --define "dtu_build $build"
  for package in "$rpm"/RPMS/*/*.rpm; do
    cp "$package" "$dist/"
    printf 'Готово: %s/%s\n' "$dist" "${package##*/}"
  done
fi
