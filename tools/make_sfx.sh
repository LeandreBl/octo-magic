#!/bin/sh
# Rebuilds assets/sfx (Sfx.RECORDED) from CC0 recordings on OpenGameArt
# (see assets/sfx/CREDITS.md): downloaded to a scratch dir, cut, looped,
# peak-normalized and encoded to mono Ogg Vorbis. Needs curl, unzip, ffmpeg.
set -e
OUT="$(cd "$(dirname "$0")/.." && pwd)/assets/sfx"
TMP="${TMP:-/tmp/make_sfx}"
SRC=https://opengameart.org/sites/default/files
mkdir -p "$OUT" "$TMP"
for f in crow_caw.wav tree_creak.flac undead-1.ogg undead-2.ogg undead-3.ogg undead-4.ogg \
		monster_roar.wav fire-1.wav storm_arwen_2022.flac qubodup-GhostMoans.zip bones_rattle.zip \
		deep_breaks.zip wet_breaks.zip squishsplat_impact.mp3 squishpop.mp3 squish_06.mp3; do
	[ -s "$TMP/$f" ] || curl -sfL -m 300 -o "$TMP/$f" "$SRC/$f"
done
unzip -oq "$TMP/qubodup-GhostMoans.zip" -d "$TMP/ghost"
unzip -oq "$TMP/bones_rattle.zip" -d "$TMP/bones"
unzip -oq "$TMP/deep_breaks.zip" -d "$TMP/deep"
unzip -oq "$TMP/wet_breaks.zip" -d "$TMP/wet"

# enc <in> <out name> <ffmpeg filter>: filtered, mono 44.1 kHz, peak at -1 dB.
enc() {
	ffmpeg -v error -y -i "$1" -af "$3,aresample=44100" -ac 1 "$TMP/x.wav"
	peak=$(ffmpeg -i "$TMP/x.wav" -af volumedetect -f null - 2>&1 | sed -n 's/.*max_volume: \(-*[0-9.]*\) dB/\1/p')
	ffmpeg -v error -y -i "$TMP/x.wav" -af "volume=$(awk "BEGIN{print -1 - ($peak)}")dB" -c:a libvorbis -q:a 4 "$OUT/$2.ogg"
}

# loop <in> <out name> <start s> <length s> <filter>: a seamless loop, its
# tail crossfaded (equal power, 2 s) into its head.
loop() {
	ffmpeg -v error -y -ss "$3" -t "$(awk "BEGIN{print $4 + 2}")" -i "$1" -af "$5" -ac 1 -ar 44100 "$TMP/l.wav"
	ffmpeg -v error -y -i "$TMP/l.wav" -filter_complex \
		"[0]asplit=3[a][b][c];[a]atrim=0:2,afade=t=in:d=2:curve=qsin[h];[b]atrim=$4,asetpts=PTS-STARTPTS,afade=t=out:d=2:curve=qsin[t];[h][t]amix=inputs=2:normalize=0[x];[c]atrim=2:$4,asetpts=PTS-STARTPTS[m];[x][m]concat=n=2:v=0:a=1" \
		"$TMP/l2.wav"
	enc "$TMP/l2.wav" "$2" "anull"
}

# Wind: a steady stretch of the storm, its rumble and hiss cut, a touch darker.
loop "$TMP/storm_arwen_2022.flac" wind_1 100 40 "highpass=f=70,lowpass=f=5000"
loop "$TMP/fire-1.wav" fire_1 0.2 2.4 "highpass=f=60"
# Crows: the caw, a slower deeper one, and a call of two.
enc "$TMP/crow_caw.wav" crow_1 "highpass=f=200,afade=t=out:st=0.45:d=0.1"
enc "$TMP/crow_caw.wav" crow_2 "highpass=f=200,asetrate=96000*0.85,aresample=96000,afade=t=out:st=0.55:d=0.1"
ffmpeg -v error -y -i "$TMP/crow_caw.wav" -filter_complex \
	"[0]highpass=f=200,asplit[a][b];[b]asetrate=96000*0.93,aresample=96000,adelay=420|420[c];[a][c]amix=inputs=2:normalize=0" "$TMP/crow3.wav"
enc "$TMP/crow3.wav" crow_3 "afade=t=out:st=0.9:d=0.15"
# Creaks: two moans of the tree, cut where it strains.
enc "$TMP/tree_creak.flac" creak_1 "atrim=0:3,highpass=f=80,afade=t=out:st=2.6:d=0.4"
enc "$TMP/tree_creak.flac" creak_2 "atrim=3.2:6.5,asetpts=PTS-STARTPTS,highpass=f=80,afade=t=in:d=0.05,afade=t=out:st=2.9:d=0.4"
for i in 1 2 3 4; do
	enc "$TMP/undead-$i.ogg" "zombie_$i" "highpass=f=60"
done
for i in 1 2 3 4 5; do
	enc "$TMP/ghost/qubodup-GhostMoans/wav/qubodup-GhostMoan0$i.wav" "ghost_$i" "highpass=f=80"
done
# Roars: the sandworm's, and a slower deeper one for the biggest.
enc "$TMP/monster_roar.wav" roar_1 "atrim=0:5,afade=t=out:st=4:d=1"
enc "$TMP/monster_roar.wav" roar_2 "atrim=0:5,asetrate=44100*0.8,aresample=44100,afade=t=out:st=5:d=1.2"
# Bones: rattles of a few knocks of the pack, close together.
ffmpeg -v error -y -i "$TMP/bones/1.ogg" -i "$TMP/bones/4.ogg" -i "$TMP/bones/6.ogg" -i "$TMP/bones/8.ogg" -filter_complex \
	"[1]adelay=60|60[b];[2]adelay=150|150[c];[3]adelay=230|230[d];[0][b][c][d]amix=inputs=4:normalize=0" "$TMP/b1.wav"
ffmpeg -v error -y -i "$TMP/bones/0.ogg" -i "$TMP/bones/3.ogg" -i "$TMP/bones/5.ogg" -i "$TMP/bones/9.ogg" -i "$TMP/bones/2.ogg" -filter_complex \
	"[1]adelay=45|45[b];[2]adelay=110|110[c];[3]adelay=200|200[d];[4]adelay=260|260[e];[0][b][c][d][e]amix=inputs=5:normalize=0" "$TMP/b2.wav"
enc "$TMP/b1.wav" bones_1 "anull"
enc "$TMP/b2.wav" bones_2 "anull"
# Cracks (a skeleton's death): dry bone breaks, their lead-in silence cut.
n=0
for i in 1 4 6; do
	n=$((n + 1))
	enc "$TMP/deep/Deep Break $i.wav" "crack_$n" "silenceremove=start_periods=1:start_threshold=-40dB,afade=t=out:st=0.5:d=0.1"
done
# Gore (a zombie's death): a wet break under a splat and a pop, a little lower, the flesh bursting.
for i in 1 2 3; do
	ffmpeg -v error -y -i "$TMP/wet/Wet Break $((i * 3)).wav" -i "$TMP/squishsplat_impact.mp3" -i "$TMP/$([ $i = 2 ] && echo squish_06 || echo squishpop).mp3" -filter_complex \
		"[0]silenceremove=start_periods=1:start_threshold=-40dB[a];[2]adelay=$((40 + 30 * i))|$((40 + 30 * i))[c];[a][1][c]amix=inputs=3:normalize=0,asetrate=44100*0.85,aresample=44100" "$TMP/g$i.wav"
	enc "$TMP/g$i.wav" "gore_$i" "afade=t=out:st=0.6:d=0.15"
done
ls -la "$OUT"
