#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

mode=profile
case "${1:-}" in
  '') ;;
  --debug|--profile|--release) mode=${1#--} ;;
  -h|--help)
    printf 'Использование: %s [--debug|--profile|--release]\n' "$0"
    printf 'По умолчанию собирается profile. Flutter можно указать через FLUTTER_BIN.\n'
    exit 0
    ;;
  *) printf 'Неизвестный параметр: %s\n' "$1" >&2; exit 2 ;;
esac
if (( $# > 1 )); then
  printf 'Выбери один режим сборки.\n' >&2
  exit 2
fi

project=$(awk '$1 == "name:" { print $2; exit }' pubspec.yaml)
version=$(awk '$1 == "version:" { print $2; exit }' pubspec.yaml)
if [[ ! "$project" =~ ^[a-z][a-z0-9_]*$ || ! "$version" =~ ^([0-9]+\.[0-9]+\.[0-9]+)\+([1-9][0-9]*)$ ]]; then
  printf 'Укажи имя проекта и версию в формате X.Y.Z+N в pubspec.yaml.\n' >&2
  exit 1
fi
build_name=${BASH_REMATCH[1]}
build_number=${BASH_REMATCH[2]}

flutter_bin=${FLUTTER_BIN:-flutter}
if ! command -v "$flutter_bin" >/dev/null 2>&1; then
  printf 'Flutter не найден. Добавь его в PATH или укажи FLUTTER_BIN.\n' >&2
  exit 127
fi

printf 'Проект: %s\nВерсия: %s\nБилд: %s\nРежим: %s\n' \
  "$project" "$build_name" "$build_number" "$mode"

"$flutter_bin" build apk "--$mode" --build-name "$build_name" --build-number "$build_number"

source_apk="build/app/outputs/flutter-apk/app-$mode.apk"
if [[ ! -s "$source_apk" ]]; then
  printf 'APK не найден: %s\n' "$source_apk" >&2
  exit 1
fi

dist_dir="build/dist/v${build_name}_b${build_number}"
output="$dist_dir/${project}_v${build_name}_b${build_number}_${mode}.apk"
mkdir -p "$dist_dir"
cp "$source_apk" "$output"
printf 'APK: %s/%s\n' "$PWD" "$output"
