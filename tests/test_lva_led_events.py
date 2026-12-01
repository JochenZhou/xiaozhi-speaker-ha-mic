import importlib.util
from pathlib import Path

MODULE = Path(__file__).parents[1] / "xiaozhi_lva/rootfs/opt/lva/led_events.py"
spec = importlib.util.spec_from_file_location("led_events", MODULE)
assert spec is not None and spec.loader is not None
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


def test_maps_lva_peripheral_states_to_speaker_led_states():
    assert module.map_event({"event": "snapshot", "data": {}}) == "idle"
    assert module.map_event({"event": "wake_word_detected"}) == "wake"
    assert module.map_event({"event": "listening"}) == "listening"
    assert module.map_event({"event": "speech_detected"}) == "listening"
    assert module.map_event({"event": "thinking"}) == "thinking"
    assert module.map_event({"event": "tts_speaking"}) == "speaking"
    assert module.map_event({"event": "tts_finished"}) == "idle"
    assert module.map_event({"event": "pipeline_error"}) == "error"
    assert module.map_event({"event": "disconnected"}) == "disconnected"
    assert module.map_event({"event": "zeroconf", "data": {"status": "connected"}}) == "idle"


def test_lva_mute_uses_muted_lamp_state():
    assert module.map_event({"event": "muted", "data": {"muted": True}}) == "muted"
    assert module.map_event({"event": "muted", "data": {"muted": False}}) == "idle"
    assert module.map_event({"event": "snapshot", "data": {"muted": True}}) == "muted"
    assert module.map_event({"event": "snapshot", "data": {"ha_connected": False}}) == "disconnected"


def test_unknown_events_do_not_change_lamp_state():
    assert module.map_event({"event": "volume_changed", "data": {"volume": 0.5}}) is None
    assert module.map_event({}) is None
