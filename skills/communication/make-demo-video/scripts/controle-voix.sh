#!/usr/bin/env bash
# Contrôle de timbre des blocs de voix : repère une prise trop brillante (voix « hélium », sifflante), à régénérer.
# Usage : controle-voix.sh <dossier_voix>   (les WAV écrits par tts.py)
# Mesure, par bloc, la part de l'énergie entre 4 et 8 kHz (dB, négatif). Les blocs bruts de tts.py vont de -21 à -15 dB ;
# le bloc 0:12-0:28 de la vidéo du 25/11 (entendu « hélium » à 0:27), mesuré sur le MP4 publié (AAC, après loudnorm),
# était à -11 dB : seule mesure positive, d'où un seuil à -13,5 dB, à ajuster ici si des blocs sains le dépassent.
# Sortie 0 : aucun bloc trop brillant. Sortie 1 : liste des blocs, à relancer avec un autre `seed` dans script.json.
# Sortie 2 : rien à mesurer, ou un bloc illisible (la sortie de ffmpeg suit) : régénère-le avant de recontrôler.
set -euo pipefail
export LC_ALL=C
dir=${1:?Usage : controle-voix.sh <dossier_voix>}
seuil=-13.5
mean_volume() {
  local sortie
  sortie=$(ffmpeg -v info -i "$1" -af "${2:+$2,}volumedetect" -f null - 2>&1) || { printf '%s\n' "$sortie" >&2; return 1; }
  printf '%s\n' "$sortie" | awk '/mean_volume/ { print $(NF-1) }'
}

shopt -s nullglob
wavs=()
for wav in "$dir"/*.wav; do
  case "$wav" in *.fast.wav) continue ;; esac
  wavs+=("$wav")
done
[ ${#wavs[@]} -gt 0 ] || { echo "Aucun WAV dans $dir" >&2; exit 2; }
bad=0
erreur=0
for wav in "${wavs[@]}"; do
  bloc=$(basename "$wav" .wav)
  if ! full=$(mean_volume "$wav") || ! band=$(mean_volume "$wav" "highpass=f=4000,lowpass=f=8000") \
     || [ -z "$full" ] || [ -z "$band" ]; then
    echo "Mesure impossible sur le bloc $bloc : régénère-le avec tts.py --only $bloc" >&2
    erreur=1
    continue
  fi
  share=$(awk -v b="$band" -v f="$full" 'BEGIN { printf "%.1f", b - f }')
  if awk -v s="$share" -v t="$seuil" 'BEGIN { exit !(s > t) }'; then
    printf '%s\t%s dB\tTROP BRILLANT : change son `seed` dans script.json, puis tts.py --only %s\n' "$bloc" "$share" "$bloc"
    bad=1
  else
    printf '%s\t%s dB\tok\n' "$bloc" "$share"
  fi
done
[ $erreur -eq 0 ] || exit 2
exit $bad
