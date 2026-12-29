# BONELAB Specular Occlusion

A PCVR mod prototype intended to reduce implausible reflection-probe highlights
on objects in locally dark environments.

## Status

This repository is in the early implementation stage.

- [x] Research the public SLZ rendering source and identify the BONELAB-era LitMAS shader entry point.
- [x] Add an independent, parameterised HLSL specular-occlusion math prototype.
- [ ] Verify the game's actual render pipeline, graphics API, and target M4 shader at runtime.
- [ ] Confirm the exact SLZ source revision matching the shipped game.
- [ ] Integrate the prototype into the LitMAS forward and SSR paths.
- [ ] Build and validate an AssetBundle in Unity 2021.3.16f1.
- [ ] Implement the IL2CPP MelonLoader runtime loader and safe material replacement.
- [ ] Test in headset and tune defaults.

See [HANDOFF.md](HANDOFF.md) for the original investigation and constraints, and
[docs/SHADER_DESIGN.md](docs/SHADER_DESIGN.md) for the shader integration contract.

## Important limitation

The HLSL prototype is not yet connected to a complete LitMAS shader and no
DLL or AssetBundle is included. Unity Editor and BONELAB game files are needed
to build and validate the final mod. The prototype must not be treated as a
working in-game fix yet.
