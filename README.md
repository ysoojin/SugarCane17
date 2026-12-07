# SugarCane17

Independent Control Center brightness and volume percentage tweak by ysoojin.

## Features
- Live brightness and volume percentages centered inside the Control Center sliders.
- Black 14-point monospaced semibold text with transparent background.
- Display only: does not change brightness or volume steps.
- Designed to coexist with VolumePercent.

## Compatibility
Beta 4 was confirmed working by the device tester on iPhone 14 Pro Max, iOS 17.0, Dopamine RootHide. Version 1.0.0 preserves that display logic and removes diagnostic logging. Other devices and iOS versions have not been verified.

## Installation
Download the RootHide DEB from [Releases](https://github.com/ysoojin/SugarCane17/releases), install and respring. Remove conflicting Control Center percentage tweaks. If issues occur, disable or uninstall and respring.

## Build
Build with RootHide Theos: `make clean package FINALPACKAGE=1`. Successful main-branch builds automatically publish versioned DEBs. Stable versions are marked as Latest; beta versions are prereleases.
