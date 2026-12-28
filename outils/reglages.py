"""Où sont le jeu, VISE et les outils sur cette machine.

Lu dans reglages.json, à la racine du projet (jamais dans git, voir reglages.exemple.json).
Une variable d'environnement TEUF_VISE, TEUF_JEU, TEUF_OPENRAGE, TEUF_BANC, TEUF_DONNEES ou TEUF_MUSIQUE passe devant.
"""
import json
import os
from pathlib import Path

RACINE = Path(__file__).resolve().parent.parent
FICHIER = RACINE / 'reglages.json'
CLES = {
    'vise': 'le dossier de VODKA où VISE est installé (il contient scripts/lib)',
    'jeu': 'le dossier « game » de GTA VI (il contient game_scarlett_master.exe)',
    'openrage': 'le programme openrage-cli',
    'banc': 'le programme vise-mod-test, pour tester sans le jeu (facultatif)',
    'donnees': 'où ranger ce qui est fabriqué (par défaut : le dossier construit)',
    'musique': 'le dossier où chercher les morceaux de musique/liste.txt (facultatif)',
}


def lire() -> dict[str, Path | None]:
    fichier = {}
    if FICHIER.exists():
        try:
            fichier = json.loads(FICHIER.read_text(encoding='utf-8-sig'))      # -sig : certains éditeurs Windows ajoutent une marque au début
        except json.JSONDecodeError as e:
            raise SystemExit(f'reglages.json est mal écrit : {e}. Sous Windows, écris les chemins avec des / ou des \\\\.')
        inconnues = set(fichier) - set(CLES)
        if inconnues:
            raise SystemExit(f'reglages.json : réglages inconnus {sorted(inconnues)}. Possibles : {sorted(CLES)}')
    out = {}
    for cle in CLES:
        valeur = os.environ.get('TEUF_' + cle.upper()) or fichier.get(cle)
        out[cle] = Path(valeur).expanduser() if valeur else None
    out['donnees'] = out['donnees'] or RACINE / 'construit'
    return out


def exiger(cle: str, dedans: str | None = None) -> Path:
    """Le chemin réglé, ou un message clair s'il manque. `dedans` : ce qu'on doit y trouver."""
    chemin = lire()[cle]
    if chemin is None:
        raise SystemExit(f'réglage « {cle} » absent : {CLES[cle]}. Copie reglages.exemple.json en reglages.json et remplis-le.')
    if not (chemin / dedans if dedans else chemin).exists():
        raise SystemExit(f'réglage « {cle} » : {chemin / dedans if dedans else chemin} n\'existe pas. Attendu : {CLES[cle]}.')
    return chemin


def donneurs() -> Path:
    return lire()['donnees'] / 'donneurs'


def modeles() -> Path:
    return lire()['donnees'] / 'teuf-modeles'
