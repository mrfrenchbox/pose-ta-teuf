"""L'installation guidée, avec de faux dossiers et de fausses réponses."""
import json

import pytest

import assistant
import installation
import reglages


@pytest.fixture
def machine(tmp_path, monkeypatch):
    (tmp_path / 'VODKA' / 'scripts' / 'lib').mkdir(parents=True)
    (tmp_path / 'GTA' / 'game').mkdir(parents=True)
    (tmp_path / 'GTA' / 'game' / 'levels.rpf').write_bytes(b'x')
    (tmp_path / 'outil' / 'bin').mkdir(parents=True)
    (tmp_path / 'outil' / 'bin' / 'openrage-cli').write_bytes(b'x')
    monkeypatch.setattr(reglages, 'FICHIER', tmp_path / 'reglages.json')
    for cle in reglages.CLES:
        monkeypatch.delenv('TEUF_' + cle.upper(), raising=False)
    return tmp_path


def repondre(*reponses):
    suite = iter(reponses)
    return lambda _question: next(suite)


def test_les_dossiers_donnes_sont_ecrits(machine):
    assistant.regler(repondre(f'"{machine / "VODKA"}"', str(machine / 'GTA'), str(machine / 'outil')))
    lus = json.loads((machine / 'reglages.json').read_text(encoding='utf-8'))
    assert lus['vise'].endswith('/VODKA') and lus['jeu'].endswith('/GTA/game') and lus['openrage'].endswith('/bin/openrage-cli')
    assistant.regler(repondre())        # tout est bon : plus aucune question


def test_un_mauvais_dossier_est_redemande_et_on_peut_passer(machine):
    assistant.regler(repondre('', str(machine), str(machine / 'VODKA'), '', ''))
    assert set(json.loads((machine / 'reglages.json').read_text(encoding='utf-8'))) == {'vise'}


def test_les_autres_reglages_sont_gardes(machine):
    (machine / 'reglages.json').write_text(json.dumps({'musique': '/sons'}), encoding='utf-8')
    assistant.regler(repondre(str(machine / 'VODKA'), '', ''))
    assert json.loads((machine / 'reglages.json').read_text(encoding='utf-8'))['musique'] == '/sons'


def test_un_dossier_regle_trop_haut_est_corrige(machine):
    trop_haut = {'vise': machine / 'VODKA', 'jeu': machine / 'GTA', 'openrage': machine / 'outil'}
    (machine / 'reglages.json').write_text(json.dumps({c: p.as_posix() for c, p in trop_haut.items()}), encoding='utf-8')
    assistant.regler(repondre())        # aucune question : on a de quoi trouver tout seul
    assert reglages.exiger('jeu', 'levels.rpf') == machine / 'GTA' / 'game'
    assert reglages.exiger('openrage').is_file()


def test_sans_openrage_on_installe_sans_fabriquer(machine, monkeypatch):
    faits = []
    monkeypatch.setattr(installation, 'installer', lambda: faits.append('installer'))
    assert assistant.lancer(lambda: faits.append('fabriquer'), repondre(str(machine / 'VODKA'), '', '')) == 0
    assert faits == ['installer']


def test_abandonner_ne_copie_rien(machine, monkeypatch):
    monkeypatch.setattr(installation, 'installer', lambda: pytest.fail('rien ne doit être copié'))

    def fermer(_question):
        raise EOFError
    assert assistant.lancer(lambda: None, fermer) == 1
