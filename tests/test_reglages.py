"""Les réglages de la machine : fichier, variables d'environnement, messages clairs."""
import json
from pathlib import Path

import pytest

import reglages


@pytest.fixture
def fichier(tmp_path, monkeypatch):
    for cle in reglages.CLES:
        monkeypatch.delenv('TEUF_' + cle.upper(), raising=False)
    f = tmp_path / 'reglages.json'
    monkeypatch.setattr(reglages, 'FICHIER', f)
    return f


def test_sans_fichier_tout_est_vide_sauf_la_sortie(fichier):
    lus = reglages.lire()
    assert lus['jeu'] is None
    assert lus['donnees'] == reglages.RACINE / 'construit'


def test_l_environnement_passe_devant_le_fichier(fichier, monkeypatch, tmp_path):
    fichier.write_text(json.dumps({'jeu': 'ailleurs'}), encoding='utf-8')
    monkeypatch.setenv('TEUF_JEU', str(tmp_path))
    assert reglages.exiger('jeu') == tmp_path


def test_une_faute_de_frappe_est_signalee(fichier):
    fichier.write_text(json.dumps({'jeux': 'C:/Jeux'}), encoding='utf-8')
    with pytest.raises(SystemExit, match='jeux'):
        reglages.lire()


def test_un_fichier_casse_est_explique(fichier):
    fichier.write_text('{"jeu": "C:\\Jeux"}', encoding='utf-8')
    with pytest.raises(SystemExit, match='mal écrit'):
        reglages.lire()


def test_la_marque_ajoutee_par_windows_ne_gene_pas(fichier):
    fichier.write_text(json.dumps({'jeu': 'C:/Jeux'}), encoding='utf-8-sig')
    assert reglages.lire()['jeu'] == Path('C:/Jeux')


def test_un_reglage_absent_dit_quoi_faire(fichier):
    with pytest.raises(SystemExit, match='reglages.exemple.json'):
        reglages.exiger('jeu')


def test_l_exemple_est_valable():
    exemple = json.loads((reglages.RACINE / 'reglages.exemple.json').read_text(encoding='utf-8'))
    assert set(exemple) <= set(reglages.CLES)
