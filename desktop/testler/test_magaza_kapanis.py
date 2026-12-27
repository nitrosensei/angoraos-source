"""Mağaza işlem sürerken kapanırsa süreçten gelen son sinyaller silinmiş nesneye dokunmaz."""
import inspect

from angora import magaza_arka as M


def test_surec_sinyalleri_once_canliligi_denetler():
    kaynak = inspect.getsource(M)
    for ad in ("def oku():", "def son(kod, _durum):"):
        govde = kaynak.split(ad, 1)[1].lstrip().splitlines()[0]
        assert govde.strip() == "if not canli():", ad
