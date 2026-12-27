"""Birim testleri: GUI'siz çalışır (python -m pytest desktop/testler). Her test kendi geçici XDG_DATA_HOME'unu kullanır;
kullanıcının gerçek ~/.local/share dizinine dokunulmaz."""
import os
import sys

import pytest

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))


@pytest.fixture
def veri(tmp_path, monkeypatch):
    d = tmp_path / "veri"
    d.mkdir()
    monkeypatch.setenv("XDG_DATA_HOME", str(d))
    return d


def bag_kurulabilir(tmp_path):
    """Windows'ta sembolik bağ yetki ister: bağ testleri gerekirse atlanır."""
    try:
        os.symlink(str(tmp_path), str(tmp_path / "_bag_denemesi"))
        os.remove(str(tmp_path / "_bag_denemesi"))
        return True
    except (OSError, NotImplementedError):
        return False
