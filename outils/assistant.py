"""Installe le mod en posant les questions une par une. Lancé par « python teuf.py » tout court, ou installer.bat / installer.sh."""
import importlib.util
import json
from collections.abc import Callable
from pathlib import Path

import reglages

QUESTIONS = {  # réglage : (question, ce qu'on perd si on passe, ou None si c'est obligatoire)
    'vise': ('Le dossier où VISE est installé', None),
    'jeu': ('Le dossier « game » de GTA VI', 'sans lui, pas de grands murs : F5 posera le petit mur du jeu'),
    'openrage': ('Le programme openrage-cli', 'sans lui, pas de grands murs : F5 posera le petit mur du jeu'),
}


def trouver(cle: str, reponse: str) -> Path | None:
    """Le chemin donné s'il est bon, en acceptant un dossier juste au-dessus. None sinon."""
    p = Path(reponse.strip().strip('"\'')).expanduser()
    if cle == 'openrage':
        essais = [p, p / 'openrage-cli.exe', p / 'openrage-cli', p / 'bin' / 'openrage-cli.exe', p / 'bin' / 'openrage-cli']
        return next((e for e in essais if e.is_file()), None)
    dedans = {'vise': 'scripts/lib', 'jeu': 'levels.rpf'}[cle]
    return next((e for e in (p, p / 'game', p / 'vodka') if (e / dedans).exists()), None)


def demander(cle: str, lire: Callable[[str], str]) -> Path | None:
    question, perdu = QUESTIONS[cle]
    print(f'\n{question}.\n  C\'est {reglages.CLES[cle]}.')
    if perdu:
        print(f'  Entrée sans rien écrire pour passer : {perdu}.')
    while True:
        reponse = lire('  Glisse-le ici, ou écris son chemin : ')
        if not reponse.strip():
            if perdu:
                return None
            continue
        chemin = trouver(cle, reponse)
        if chemin:
            return chemin
        print('  Ce n\'est pas le bon. Essaie encore.')


def regler(lire: Callable[[str], str]) -> None:
    """Garde ce qui est déjà bien réglé, demande le reste, et l'écrit dans reglages.json."""
    actuels = reglages.lire()
    nouveaux = {}
    for cle in QUESTIONS:
        chemin = trouver(cle, str(actuels[cle])) if actuels[cle] else None
        if chemin:
            print(f'[ok] {cle} : {chemin}')
            if chemin != actuels[cle]:      # réglé un dossier trop haut : on garde le bon
                nouveaux[cle] = chemin.as_posix()
            continue
        chemin = demander(cle, lire)
        if chemin:
            nouveaux[cle] = chemin.as_posix()
    if nouveaux:
        fichier = reglages.FICHIER
        avant = json.loads(fichier.read_text(encoding='utf-8')) if fichier.exists() else {}
        fichier.write_text(json.dumps(avant | nouveaux, ensure_ascii=False, indent=4) + '\n', encoding='utf-8')


def lancer(fabriquer: Callable[[], None], lire: Callable[[str], str] = input) -> int:
    print('Teknivice : installation. Ferme le jeu avant de continuer.')
    manquants = [m for m in ('numpy', 'PIL') if importlib.util.find_spec(m) is None]
    if manquants:
        raise SystemExit('il manque des bibliothèques Python : pip install -r requirements.txt')
    try:
        regler(lire)
    except (EOFError, KeyboardInterrupt):
        print('\nInstallation arrêtée, rien n\'a été copié.')
        return 1
    lus = reglages.lire()
    if lus['jeu'] and lus['openrage']:
        if not reglages.donneurs().is_dir():
            print('\nJe lis dans ton jeu de quoi habiller les modèles 3D...')
            import donneurs
            donneurs.extraire()
        print('\nJe fabrique les murs, la déco et les lumières...')
        fabriquer()
    import installation
    print()
    installation.installer()
    print('\nC\'est prêt. Lance le jeu : F5 pose le mur, Suppr ouvre le menu.')
    return 0
