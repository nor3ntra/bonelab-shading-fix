# Third-party notices

## Stress Level Zero Custom-URP

The build preparation script fetches Stress Level Zero's Custom-URP repository at commit f57d7bd6b76259150c1074f45bf0356ceae1a413. The source is downloaded locally at build time and is not vendored in this repository.

The upstream LICENSE.md identifies the package as Unity Universal Render Pipeline code licensed under the Unity Companion License for Unity-dependent projects. Review the license text and the current Unity Companion License terms before distributing modified shader source or bundles.

Upstream repository:
https://github.com/StressLevelZero/Custom-URP

Pinned source commit:
https://github.com/StressLevelZero/Custom-URP/commit/f57d7bd6b76259150c1074f45bf0356ceae1a413

## Unity

Unity Editor 2021.3.16f1 is required by the generated project configuration. Unity is proprietary software; this repository does not include Unity binaries.

## MelonLoader

The runtime mod targets the net6 IL2CPP MelonLoader API and compiles against the locally installed MelonLoader and BONELAB-generated assemblies. MelonLoader is distributed separately under its own license:
https://github.com/LavaGang/MelonLoader

## AudioLink shader include

The BONELAB-era LitMAS AudioLink shader imports AudioLink shader include files from the SLZ Custom-URP source tree. The preparation script copies the AudioLink shader include directory with the upstream source. Its LICENSE.txt contains an MIT-style permission grant and notices for the upstream authors llealloo, cnlohr, and lox9973. The AudioLink shader include code is included as a compile-time dependency; this project does not include the example music/audio content referenced in the AudioLink README.
