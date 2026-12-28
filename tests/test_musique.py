"""Les kicks se retrouvent sur un son fabriqué, et la musique du joueur se lit bien."""
import wave

import numpy as np
import pytest

import kicks
import musique

TAUX = 44100


def ecrire_kicks(chemin, bpm, secondes, debut=0.5):
    """Un kick qui descend de 120 à 50 Hz à chaque temps."""
    x = np.zeros(int(TAUX * secondes), 'float32')
    t = np.arange(int(TAUX * 0.18)) / TAUX
    kick = np.sin(2 * np.pi * (50 * t + 70 * 0.03 * (1 - np.exp(-t / 0.03)))) * np.exp(-t / 0.06)
    for k in np.arange(debut, secondes - 0.3, 60 / bpm):
        i = int(k * TAUX)
        x[i:i + len(kick)] += kick
    with wave.open(str(chemin), 'wb') as w:
        w.setparams((1, 2, TAUX, len(x), 'NONE', ''))
        w.writeframes((x * 28000).astype('<i2').tobytes())


@pytest.mark.parametrize('bpm', [150, 172, 190])
def test_retrouve_le_tempo_et_les_kicks(tmp_path, bpm):
    son = tmp_path / 'son_01.wav'
    ecrire_kicks(son, bpm, 60)
    ligne, _ = kicks.analyser(str(son))
    assert '["son_01.wav"]' in ligne
    trouve = float(ligne.split('bpm = ')[1].split(',')[0])
    premier = int(ligne.split('first = ')[1].split(',')[0])
    battement = 60000 / bpm
    assert trouve == pytest.approx(bpm, abs=1)
    ecart = (premier - 500) % battement
    assert min(ecart, battement - ecart) < 40


@pytest.mark.parametrize('brut, propre', [
    ('03 - Artiste_Titre', 'Artiste Titre'),
    ('Artiste - Titre [dQw4w9WgXcQ]', 'Artiste - Titre'),
    ('Artiste - Titre (Free Download)', 'Artiste - Titre'),
    ('23', '23'),
])
def test_titre_propre(brut, propre):
    assert musique.titre_propre(brut) == propre


def test_les_dossiers_donnent_l_ambiance(tmp_path, monkeypatch):
    monkeypatch.setattr(musique, 'MUSIQUE', tmp_path)
    (tmp_path / 'acid').mkdir()
    for nom in ('b.mp3', 'a.flac', 'pochette.jpg'):
        (tmp_path / 'acid' / nom).touch()
    assert [(a, t) for a, _, t in musique.des_dossiers()] == [('acid', 'a'), ('acid', 'b')]


def test_une_liste_mal_ecrite_est_refusee(tmp_path, monkeypatch):
    monkeypatch.setattr(musique, 'MUSIQUE', tmp_path)
    (tmp_path / 'liste.txt').write_text('# commentaire\nhardstyle|fichier|titre\n', encoding='utf-8')
    with pytest.raises(SystemExit, match='hardstyle'):
        musique.de_la_liste()


def test_la_fiche_protege_les_guillemets(tmp_path, monkeypatch):
    monkeypatch.setattr(musique, 'FICHE', tmp_path / 'teuf_morceaux.luau')
    musique.ecrire_fiche([('acid', 'son_01.wav', 'Le "gros" \\ kick')], [])
    assert r'title = "Le \"gros\" \\ kick"' in musique.FICHE.read_text(encoding='utf-8')


def test_la_liste_ignore_les_fichiers_qui_ne_sont_pas_du_son(tmp_path, monkeypatch):
    sons = tmp_path / 'sons'
    sons.mkdir()
    for nom in ('Artiste - Morceau.jpg', 'Artiste - Morceau.mp3', 'Artiste - Seul.jpg'):
        (sons / nom).touch()
    monkeypatch.setattr(musique, 'MUSIQUE', tmp_path)
    monkeypatch.setattr(musique.reglages, 'exiger', lambda _cle: sons)
    liste = tmp_path / 'liste.txt'
    liste.write_text('acid|Artiste - Morceau|Mon titre\n', encoding='utf-8')
    assert musique.de_la_liste() == [('acid', sons / 'Artiste - Morceau.mp3', 'Mon titre')]
    liste.write_text('acid|Artiste - Seul|Une pochette sans morceau\n', encoding='utf-8')
    with pytest.raises(SystemExit, match='introuvables'):
        musique.de_la_liste()


def test_la_liste_accepte_la_marque_ajoutee_par_windows(tmp_path, monkeypatch):
    (tmp_path / 'Artiste - Morceau.mp3').touch()
    monkeypatch.setattr(musique, 'MUSIQUE', tmp_path)
    monkeypatch.setattr(musique.reglages, 'exiger', lambda _cle: tmp_path)
    (tmp_path / 'liste.txt').write_text('acid|Artiste - Morceau|Mon titre\n', encoding='utf-8-sig')
    assert musique.de_la_liste() == [('acid', tmp_path / 'Artiste - Morceau.mp3', 'Mon titre')]
