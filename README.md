# 40 Hz

A Mac app that flashes the built-in screen and plays a tick, forty times a second.

Start sets the panel to 120 Hz. The picture is two bright frames and one dark frame, about 17 ms on and 8 ms off. Stop, Esc, or quitting puts the previous refresh rate back. So does a restart if the app is killed while it is running.

The tick is a 1 ms, 10 kHz tone in both ears, which is the sound used by Martorell et al. Their light was an equal 12.5 ms on and 12.5 ms off. A 120 Hz laptop panel cannot hold those two halves, so the flash here is the steady pattern it can hold.

https://doi.org/10.1016/j.cell.2019.02.014

Skip it if flicker, a seizure, or migraine aura has been a problem.

## Build

```sh
./build.sh
open FortyHz.app
```

`FortyHz.app/Contents/MacOS/FortyHz --self-test` checks the tick and the frame pattern.

`FortyHz.app/Contents/MacOS/FortyHz --verify` runs the flash for about a second, prints the measured frame rate, and restores the display.
