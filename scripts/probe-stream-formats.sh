#!/usr/bin/env bash
# Phase 0 evidence (docs/superpowers/specs/2026-11-15-multi-platform-design.md): what the household's
# extensions really return, and whether a 2023+ Samsung TV (Tizen 7+, AVPlay) could play it.
# Usage: scripts/probe-stream-formats.sh [streams-per-title] > stream-formats.tsv
#        scripts/probe-stream-formats.sh --self-test
# The extension URL is read from a hidden prompt (it embeds keys): it is never printed, logged or stored.
# Rules come from Samsung's 2023 TV video specification: containers MKV/MP4/TS for HEVC, no DTS since Tizen 7.
# TrueHD and FLAC are not listed there; PGS subtitles are not documented for AVPlay (marked "unknown").
set -euo pipefail

# Popular titles across eras and studios; series use imdb:season:episode.
TITLES="movie:tt0111161 movie:tt0468569 movie:tt1375666 movie:tt0816692 movie:tt15398776 movie:tt1160419
movie:tt6718170 movie:tt9362722 movie:tt0133093 movie:tt0110912 movie:tt10366206 movie:tt1517268
series:tt0903747:1:1 series:tt0944947:1:1 series:tt11280740:1:1 series:tt4574334:1:1 series:tt7366338:1:1
series:tt2442560:1:1 series:tt14452776:1:1 series:tt1190634:1:1"

# Reads ffprobe JSON on stdin, prints one TSV row (without the title column).
classify() {
  jq -r '
    def has_any($l): any(.[]; . as $x | $l | index($x));
    (.format.format_name // "?") as $fmt
    | (.streams // []) as $all
    | ([$all[] | select(.codec_type == "video" and (.disposition.attached_pic // 0) == 0)][0] // {}) as $v
    | [$all[] | select(.codec_type == "audio") | .codec_name] | unique as $a
    | [$all[] | select(.codec_type == "subtitle") | .codec_name] | unique as $s
    | (if ($v.color_transfer // "") == "smpte2084" then "HDR10"
       elif ($v.color_transfer // "") == "arib-std-b67" then "HLG" else "SDR" end) as $hdr0
    | (if any($v.side_data_list[]?; .side_data_type == "DOVI configuration record") then "DV" else $hdr0 end) as $hdr
    | (($fmt | test("matroska|mp4|mov|mpegts")) and (["h264","hevc","av1","vp9","vc1"] | index($v.codec_name // "")) != null) as $video_ok
    | ($a | has_any(["aac","ac3","eac3","opus","mp3","vorbis"])) as $audio_ok
    | (if ($s | length) == 0 then "none" elif ($s | has_any(["hdmv_pgs_subtitle","dvd_subtitle"])) then "unknown" else "text" end) as $subs
    | [ $fmt, ($v.codec_name // "?"), ($v.profile // "?"), (($v.width // 0) | tostring) + "x" + (($v.height // 0) | tostring),
        $hdr, ($a | join(",")), ($s | join(",")),
        (if $video_ok and $audio_ok then "yes" else "no" end), $subs ] | @tsv'
}

self_test() {
  local ok='{"format":{"format_name":"matroska,webm"},"streams":[{"codec_type":"video","codec_name":"hevc","profile":"Main 10","width":3840,"height":2160,"color_transfer":"smpte2084"},{"codec_type":"audio","codec_name":"eac3"},{"codec_type":"subtitle","codec_name":"subrip"}]}'
  local dts='{"format":{"format_name":"matroska,webm"},"streams":[{"codec_type":"video","codec_name":"h264","width":1920,"height":1080},{"codec_type":"audio","codec_name":"dts"},{"codec_type":"subtitle","codec_name":"hdmv_pgs_subtitle"}]}'
  [[ "$(echo "$ok" | classify)" == $'matroska,webm\thevc\tMain 10\t3840x2160\tHDR10\teac3\tsubrip\tyes\ttext' ]] || { echo "self-test: playable case failed" >&2; exit 1; }
  [[ "$(echo "$dts" | classify | cut -f8,9)" == $'no\tunknown' ]] || { echo "self-test: DTS case failed" >&2; exit 1; }
  [[ "$(echo '{}' | classify | cut -f8)" == "no" ]] || { echo "self-test: empty probe failed" >&2; exit 1; }
  echo "self-test ok"
}

[[ "${1:-}" == "--self-test" ]] && { self_test; exit 0; }
per_title="${1:-3}"

read -r -s -p "Extension base URL (hidden): " base </dev/tty; echo >&2
base="${base%/manifest.json}"; base="${base%/}"

printf 'title\trank\tcontainer\tvideo\tprofile\tsize\thdr\taudio\tsubtitles\tsamsung_2023_plays\tsubtitles_on_samsung\n'
for entry in $TITLES; do
  type="${entry%%:*}"; id="${entry#*:}"
  urls=$(curl -fsS --max-time 20 "$base/stream/$type/$id.json" 2>/dev/null \
    | jq -r --argjson n "$per_title" '[.streams[]? | select(.url != null) | .url][:$n][]' || true)
  rank=0
  while IFS= read -r url; do
    [[ -z "$url" ]] && continue
    rank=$((rank + 1))
    echo "probing $id #$rank" >&2
    probe=$(ffprobe -v error -rw_timeout 20000000 -show_format -show_streams -of json "$url" 2>/dev/null || true)
    if [[ "$(jq '(.streams // []) | length' <<< "${probe:-null}" 2>/dev/null || echo 0)" == "0" ]]; then
      printf '%s\t%s\tunreachable\n' "$id" "$rank"
    else
      printf '%s\t%s\t%s\n' "$id" "$rank" "$(echo "$probe" | classify)"
    fi
  done <<< "$urls"
  [[ $rank -eq 0 ]] && printf '%s\t0\tno-direct-stream\n' "$id"
done
