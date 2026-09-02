# Viseme integration contract (v2)

The Workbench owns viseme inference, fallback generation, wire encoding,
decoding, and avatar animation. TwoVoip remains an audio library and may expose
only generic audio-frame/prefix hooks.

## Availability must never gate VoIP

Viseme transmission has two interchangeable producers behind one Workbench
interface:

1. The model producer is selected only when the required native classes and a
   compatible ONNX model are available and initialize successfully.
2. Otherwise the fallback producer maps audio amplitude to the `aa` viseme and
   silence to the neutral viseme.

Both producers emit the same canonical data. Failure during model setup or
inference switches to fallback data; it must not stop microphone capture, Opus
encoding, networking, or playback.

Optional native classes must be discovered at runtime with
`ClassDB.class_exists()`. Optional files must be checked with
`FileAccess.file_exists()`. Workbench scenes and always-loaded scripts must not
declare native optional types or `preload()` optional addon resources.

## Receiving is unconditional

Receiving and animating a valid viseme stream is pure Workbench/GDScript
functionality and must remain fully operational without ONNX Runtime, the Mel
frontend, a resampler extension, or model files. A receiver never needs the
sender's inference implementation.

The receiver consumes prefix data only after TwoVoip has put the corresponding
audio packets into playback order. Packet loss, duplication, and reordering
must not permanently corrupt animation state.

## Development and releases

Local development links these optional addon trees into `addons/`:

- `godot-onnx-loader/addons/onnx_loader`
- `godot-speexdsp/addons/speexdsp`
- `vizemes-align/addons/vizemes_mel`
- `vizemes-align/godot-demo/addons/vizeme-onnxmodels`

A release may bundle these dependencies, but the ordinary plugin and fallback
path must also be tested with all four absent.
