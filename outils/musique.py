"""Prépare TA musique pour le mod : WAV mono (le jeu ne prend pas le mp3, 32 Mo maximum par fichier), puis cherche les kicks.

Deux façons de donner des morceaux, à mélanger comme on veut :
- poser des fichiers dans musique/tribe, musique/tekno, musique/acid ou musique/melo (mp3, flac, wav, ogg, m4a) ;
- écrire musique/liste.txt, une ligne par morceau : ambiance|début du nom de fichier|titre affiché,
  cherchés dans le dossier « musique » de reglages.json.

Écrit mod/teuf/son_NN.wav et mod/lib/teuf_morceaux.luau. Rien de tout ça ne va dans git : ta musique reste chez toi.
"""
import os
import re
import shutil
import subprocess
import sys
import wave
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor
from pathlib import Path

import kicks
import reglages

AMBIANCES = ('tribe', 'tekno', 'acid', 'melo')
FORMATS = {'.mp3', '.flac', '.wav', '.ogg', '.opus', '.m4a', '.aac', '.aiff', '.aif', '.wma'}
LONGUEUR_MAX, FONDU = 370, 8          # secondes ; 32 Mo font 380 s en mono 44,1 kHz
SILENCE = 'silenceremove=start_periods=1:start_threshold=-50dB'
MUSIQUE = reglages.RACINE / 'musique'
SORTIE = reglages.RACINE / 'mod' / 'teuf'
FICHE = reglages.RACINE / 'mod' / 'lib' / 'teuf_morceaux.luau'
Morceau = tuple[str, Path, str]       # ambiance, fichier, titre


def titre_propre(nom: str) -> str:
    """« 03 - Artiste_Titre [abc123] » devient « Artiste Titre »."""
    # l'identifiant YouTube d'abord : il peut contenir un « _ ». Un mot ordinaire de 11 lettres n'en est pas un.
    t = re.sub(r'\s*\[(?![A-Z]?[a-z]+\]|[A-Z]+\])[A-Za-z0-9_-]{11}\]', '', nom)
    t = re.sub(r'\s*[\[(](official.*?|free([ -]*(download|dl|release|track)\b.*?)?)[\])]', '', t.replace('_', ' '), flags=re.IGNORECASE)
    t = re.sub(r'^\d{1,3}\s*[-.)]\s*', '', t)
    return re.sub(r'\s+', ' ', t).strip() or nom


def des_dossiers() -> list[Morceau]:
    out = []
    for a in AMBIANCES:
        for f in sorted((MUSIQUE / a).glob('*')) if (MUSIQUE / a).is_dir() else []:
            if f.suffix.lower() in FORMATS:
                out.append((a, f, titre_propre(f.stem)))
    return out


def trouver(fichiers: list[Path], bout: str) -> Path | None:
    """Le premier fichier dont le nom commence par `bout`, sinon celui qui le contient."""
    return next((f for f in fichiers if f.name.startswith(bout)), None) or next((f for f in fichiers if bout in f.name), None)


def de_la_liste() -> list[Morceau]:
    liste = MUSIQUE / 'liste.txt'
    if not liste.exists():
        return []
    lignes = [x for x in liste.read_text(encoding='utf-8').splitlines() if x.strip() and not x.startswith('#')]
    choix = [x.split('|') for x in lignes]
    fautes = [x for x, c in zip(lignes, choix) if len(c) != 3 or c[0] not in AMBIANCES]
    if fautes:
        raise SystemExit(f'musique/liste.txt, lignes mal écrites (ambiance|nom de fichier|titre) : {fautes}')
    dossier = reglages.exiger('musique')
    fichiers = sorted(Path(d) / n for d, _, noms in os.walk(dossier) for n in noms if Path(n).suffix.lower() in FORMATS)
    out = [(a, trouver(fichiers, bout), titre) for a, bout, titre in choix]
    absents = [titre for _, f, titre in out if f is None]
    if absents:
        raise SystemExit(f'introuvables dans {dossier} : {absents}')
    return out


def convertir(source: Path, sortie: Path) -> str | None:
    """Rend un message si le fichier est illisible."""
    filtres = (f'{SILENCE},areverse,{SILENCE},areverse,atrim=0:{LONGUEUR_MAX},asetpts=N/SR/TB,'
               f'loudnorm=I=-12:TP=-1,aresample=44100')
    r = subprocess.run(['ffmpeg', '-nostdin', '-v', 'error', '-y', '-i', str(source), '-map', '0:a:0', '-map_metadata', '-1',
                        '-af', filtres, '-ac', '1', '-ar', '44100', '-c:a', 'pcm_s16le', str(sortie)],
                       capture_output=True, text=True, encoding='utf-8', errors='replace')
    if r.returncode != 0:
        return f'{source.name} : illisible, laissé de côté ({(r.stderr.strip() or "erreur inconnue").splitlines()[-1][:120]})'
    with wave.open(str(sortie)) as w:
        duree = w.getnframes() / w.getframerate()
    if duree < 40:
        return f'{source.name} : trop court ({duree:.0f} s), laissé de côté'
    return None


def ecrire_fiche(morceaux: list[tuple[str, str, str]], lignes: list[str]) -> None:
    def propre(t: str) -> str:
        return t.replace('\\', '\\\\').replace('"', '\\"')
    texte = ['-- Écrit par « python teuf.py musique » : ta musique, à ne pas publier.',
             '-- first : premier kick en ms ; gaps : un caractère par écart entre deux kicks (code moins 35, en pas de 10 ms) ;',
             '-- low / high : force des basses et des aigus à chaque kick (0 à 9).', 'return {', 'tracks = {']
    texte += [f'\t{{ file = "{f}", title = "{propre(t)}", genre = "{a}" }},' for a, f, t in morceaux]
    FICHE.write_text('\n'.join(texte + ['},', 'beats = {'] + lignes + ['},', '}', '']), encoding='utf-8')


def preparer() -> None:
    if not shutil.which('ffmpeg'):
        raise SystemExit('ffmpeg est introuvable : installe-le (https://ffmpeg.org), il sert à lire ta musique')
    for a in AMBIANCES:
        (MUSIQUE / a).mkdir(parents=True, exist_ok=True)
    choix = des_dossiers() + de_la_liste()
    SORTIE.mkdir(parents=True, exist_ok=True)
    for vieux in SORTIE.glob('son_*.wav*'):
        vieux.unlink()
    if not choix:
        FICHE.unlink(missing_ok=True)
        print('aucun morceau dans musique/ : le mod prendra la radio du jeu')
        return
    moitie = max(1, (os.cpu_count() or 4) // 2)
    bruts = [SORTIE / f'son_{i:02d}.wav' for i in range(1, len(choix) + 1)]
    with ThreadPoolExecutor(moitie) as pool:
        soucis = list(pool.map(convertir, [f for _, f, _ in choix], bruts))
    for brut, souci in zip(bruts, soucis):
        if souci:
            print(souci, file=sys.stderr)
            brut.unlink(missing_ok=True)
    gardes = [(a, brut, t) for (a, _, t), brut, souci in zip(choix, bruts, soucis) if not souci]
    with ProcessPoolExecutor(moitie) as pool:
        analyses = list(pool.map(kicks.analyser, [str(b) for _, b, _ in gardes]))
    for (a, _, t), (_, bilan) in zip(gardes, analyses):
        print(f'{a:5}  {bilan}  {t}')
    ecrire_fiche([(a, b.name, t) for a, b, t in gardes], [ligne for ligne, _ in analyses])
    print(f'{len(gardes)} morceaux prêts, {len(choix) - len(gardes)} laissés de côté')


if __name__ == '__main__':
    preparer()
