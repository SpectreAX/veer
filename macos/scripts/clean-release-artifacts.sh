#!/bin/zsh
# Cleans redundant release/snapshot artifacts inside macos/dist/ after publishing a release.
# Preserves Veer.app, appcast.xml, and the DMG/notes/checklist matching the kept version.
#   scripts/clean-release-artifacts.sh [--dry-run] [--keep-version <version>]
set -eu
cd "${0:A:h}/.."

dry_run=false
keep_version=""
while (( $# )); do
  case "$1" in
    --dry-run) dry_run=true; shift ;;
    --keep-version)
      (( $# >= 2 )) || { print -u2 "--keep-version 缺少参数"; exit 1; }
      keep_version="$2"
      shift 2
      ;;
    *) print -u2 "未知参数：$1"; exit 1 ;;
  esac
done

dist_dir="${VEER_DIST_DIR:-$PWD/dist}"
if [[ ! -d "$dist_dir" ]]; then
  print -r -- "没有可清理的目录：$dist_dir"
  exit 0
fi

if [[ -z "$keep_version" ]]; then
  if [[ -f "$dist_dir/Veer.app/Contents/Info.plist" ]]; then
    keep_version="$(plutil -extract CFBundleShortVersionString raw "$dist_dir/Veer.app/Contents/Info.plist")"
  elif [[ -f "Resources/Info.plist" ]]; then
    keep_version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
  fi
fi

if [[ -z "$keep_version" ]]; then
  print -u2 "无法确定需要保留的版本号，请传 --keep-version <version>。"
  exit 1
fi

typeset -a targets
setopt NULL_GLOB

for dmg in "$dist_dir"/Veer-*.dmg; do
  [[ "${dmg:t}" == "Veer-${keep_version}.dmg" ]] && continue
  targets+=("$dmg")
done

for note in "$dist_dir"/notes-*.html; do
  [[ "${note:t}" == "notes-${keep_version}.html" ]] && continue
  targets+=("$note")
done

for checklist in "$dist_dir"/checklist-*.md; do
  [[ "${checklist:t}" == "checklist-${keep_version}.md" ]] && continue
  targets+=("$checklist")
done

if [[ -d "$dist_dir/builds" ]]; then
  for item in "$dist_dir"/builds/*; do
    [[ "${item:t}" == ".DS_Store" ]] && continue
    targets+=("$item")
  done
fi

if [[ -d "$dist_dir/snapshots" ]]; then
  for item in "$dist_dir"/snapshots/*; do
    [[ "${item:t}" == ".DS_Store" ]] && continue
    targets+=("$item")
  done
fi

[[ -e "$dist_dir/VeerSnapshots.app" ]] && targets+=("$dist_dir/VeerSnapshots.app")

unsetopt NULL_GLOB

integer total_kb=0
integer count=0
for item in "${targets[@]}"; do
  kb="$(du -sk "$item" | awk '{print $1}')"
  total_kb=$((total_kb + kb))
  count=$((count + 1))
  if $dry_run; then
    print -r -- "[dry-run] $item (${kb} KiB)"
  else
    rm -rf "$item"
    print -r -- "removed $item (${kb} KiB)"
  fi
done

if (( count == 0 )); then
  print -r -- "没有多余的旧产物（保留版本：$keep_version）。"
else
  total_mb=$(awk -v kb="$total_kb" 'BEGIN { printf "%.1f", kb / 1024 }')
  action=$($dry_run && print -r -- "预计清理" || print -r -- "已清理")
  print -r -- "$action $count 项（${total_mb} MiB），保留版本：$keep_version"
fi
