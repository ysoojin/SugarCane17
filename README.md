# SugarCane17

Independent Control Center brightness and volume percentage tweak by ysoojin.

## Features
- Live brightness and volume percentages centered inside the Control Center sliders.
- Black 14-point monospaced semibold text with transparent background.
- Brightness and volume sliders snap to 5 percentage point increments when adjusted by touch.
- Hardware volume buttons adjust by 5 percentage points while Control Center is open.
- Designed to coexist with VolumePercent.

## Compatibility
Version 1.1.0 retains the display and 5-percentage-point control logic confirmed working by the device tester in 1.1.0 beta 3 on iPhone 14 Pro Max, iOS 17.0, Dopamine RootHide, and removes diagnostic logging. Other devices and iOS versions have not been verified. VolumePercent remains responsible for hardware volume steps outside Control Center.

## Installation
Download the RootHide DEB from [Releases](https://github.com/ysoojin/SugarCane17/releases), install and respring. Remove conflicting Control Center percentage tweaks. If issues occur, disable or uninstall and respring.

## Build
Build with RootHide Theos: `make clean package FINALPACKAGE=1`. Successful main-branch builds automatically publish versioned DEBs. Stable versions are marked as Latest; beta versions are prereleases.
