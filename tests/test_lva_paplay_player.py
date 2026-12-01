import importlib.util
from pathlib import Path

FILE = (
    Path(__file__).resolve().parents[1]
    / "xiaozhi_lva/rootfs/opt/lva/paplay_player.py"
)


def load():
    spec = importlib.util.spec_from_file_location("paplay_player", FILE)
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def test_volume_mapping():
    mod = load()
    player = mod.LibMpvPlayer(name="test")
    assert player._volume_raw() == 65536
    player.set_volume(50)
    assert player._volume_raw() == 32768
    player.duck(0.5)
    assert player._volume_raw() == 16384
    player.unduck()
    assert player._volume_raw() == 32768


def test_initial_state():
    mod = load()
    player = mod.LibMpvPlayer(name="test")
    assert player.state().name == "IDLE"
    assert player._proc is None
