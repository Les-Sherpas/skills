#!/usr/bin/env bash
# Concat des séquences (sans réencodage) + pose de chaque bloc de voix à 0,3 s du début de sa séquence.
# Usage : assemble.sh <dossier_travail> <sortie.mp4>
# Écrit aussi <sortie>.chapitres.txt (sans .mp4) : « m:ss Titre » par séquence, calculé sur les durées ffprobe réelles.
# Le titre vient du champ « titre » du bloc dans <travail>/script.json ; il manque, le fichier est absent ou illisible : échec.
# Attend <travail>/seq/<id>.mp4 et <travail>/voice/<id>.wav, mêmes noms, triés dans l'ordre de la vidéo.
set -euo pipefail
export LC_ALL=C # sinon awk, en locale française, lit « 5.52 » comme 5 et fausse le contrôle de durée
work=${1:?Usage : assemble.sh <dossier_travail> <sortie.mp4>}
out=${2:?Usage : assemble.sh <dossier_travail> <sortie.mp4>}
offset_ms=$(jq -r '.video.voice_offset * 1000 | floor' "$(dirname "$0")/../config.json")
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

inputs=() filter="" labels="" n=0 durations=""
for seq in "$work"/seq/*.mp4; do
  id=$(basename "$seq" .mp4); wav="$work/voice/$id.wav"
  [ -f "$wav" ] || { echo "Voix manquante pour la séquence $id : $wav" >&2; exit 1; }
  echo "file '$(cd "$(dirname "$seq")" && pwd)/$id.mp4'" >> "$tmp/list.txt"
  dur=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$seq")
  voice_end=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$wav" | awk -v o="$offset_ms" '{print $1 + o / 1000}')
  # La voix serait coupée net (atrim plus bas) : on refuse plutôt que de livrer une phrase tronquée.
  awk -v v="$voice_end" -v d="$dur" 'BEGIN { exit !(v > d + 0.02) }' \
    && { echo "Séquence $id trop courte : la voix finit à ${voice_end} s, la vidéo à ${dur} s. Allonge SCENE.duration et re-rends-la." >&2; exit 1; }
  durations+="$dur	$id"$'\n'
  inputs+=(-i "$wav")
  # Voix décalée de 0,3 s puis complétée en silence jusqu'à la durée exacte de la séquence.
  filter+="[$n:a]aresample=48000,aformat=channel_layouts=mono,adelay=${offset_ms},apad=whole_dur=${dur},atrim=0:${dur}[a$n];"
  labels+="[a$n]"; n=$((n + 1))
done
[ "$n" -gt 0 ] || { echo "Aucune séquence dans $work/seq" >&2; exit 1; }

# Avant tout encodage : un titre manquant doit échouer ici, pas après la vidéo.
printf '%s' "$durations" | node "$(dirname "$0")/chapitres.mjs" "$work/script.json" > "$tmp/chapitres.txt"
[ -s "$tmp/chapitres.txt" ] || { echo "Chapitres vides : chapitres.mjs n'a rien écrit pour $work/script.json." >&2; exit 1; }
ffmpeg -y -v error -f concat -safe 0 -i "$tmp/list.txt" -c copy "$tmp/video.mp4"
ffmpeg -y -v error "${inputs[@]}" -filter_complex "${filter}${labels}concat=n=$n:v=0:a=1,loudnorm=I=-16:TP=-1.5:LRA=11,aresample=48000[a]" \
  -map '[a]' -c:a aac -b:a 192k "$tmp/voice.m4a"
ffmpeg -y -v error -i "$tmp/video.mp4" -i "$tmp/voice.m4a" -map 0:v -map 1:a -c copy -shortest -movflags +faststart "$out"
mv "$tmp/chapitres.txt" "${out%.mp4}.chapitres.txt"
echo "$out	$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$out") s"
