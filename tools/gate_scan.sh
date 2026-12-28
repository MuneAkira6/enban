#!/bin/sh
# 每张按隔行编码的碟，正片（最大的片段）里取 6 处各 60 秒，看闸门开多久。用法：sh gate_scan.sh <放碟的目录> <编好的 gate_scan>    每处一行：碟、秒、总张数、开着的张数、开的位置
find "$1" -path '*/BDMV/STREAM' -not -path '*/BACKUP/*' | sort | while read -r d; do
  f=$(ls -S "$d"/*.m2ts | head -1)
  info=$(ffprobe -v error -select_streams v:0 -show_entries stream=r_frame_rate:format=duration -of csv=p=0 "$f" </dev/null | tr '\n' ' ')
  case $info in 30000/1001*) ;; *) continue ;; esac
  length=$(echo "$info" | awk '{print int($2)}')
  for k in 1 3 5 7 9 11; do
    at=$((length * k / 12))
    printf '%s\t%s\t' "$(echo "$f" | sed "s#^$1/##; s#/BDMV/STREAM/#/#")" "$at"
    ffmpeg -nostdin -v quiet -threads 6 -ss "$at" -i "$f" -map 0:v:0 -t 60 -vf extractplanes=y -fps_mode passthrough -f rawvideo - | "$2"
  done
done
