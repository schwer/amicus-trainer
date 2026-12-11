# Amicus Prime BLE protocol notes

These are our own notes. The protocol facts come from community reverse engineering in
[roelvan/amicus-ble](https://github.com/roelvan/amicus-ble) (derived from the official Android app,
tested on robot firmware 7.1). That repo has no license, so we use it only as a reference for how the
protocol works; none of its code is copied here. Check behaviour on our own robot before relying on it.

## Connection
- Service UUID: `a7bdef44-a80c-11e7-abc4-cec278b6b50a`
- One characteristic for writes and notifications: `a7bdf2aa-a80c-11e7-abc4-cec278b6b50a`
- Subscribe to notifications, then wait about 1 s before sending commands.
- Never pair the robot in iOS Bluetooth settings. Only one connection is allowed, so close the official app.
- Poll get-state (0x05) about every 2 s as a keepalive.
- The robot keeps playing if Bluetooth drops: always send stop (0x21) before disconnecting or starting a new drill.

## Frame
`0x2A, length (u16 LE, includes the 4 header bytes), command, payload…` — no checksum.
Replies usually echo the command byte. Status `0xF0` = OK (`0x00` on old firmware); `0xF1`–`0xF4`, `0xFA` = errors;
a one-byte payload `0x07` = protocol error.

## Ball (7 bytes + state)
| byte | field | raw range | meaning |
|---|---|---|---|
| 0–1 | trajectory (u16 LE) | 0–153 | head angle / height |
| 2 | spin | 0–12 | −5…+7, raw 5 = none |
| 3 | side spin | 0–12 | 15° steps, raw 6 = none |
| 4 | speed | 0–24 | shown as 1–25 |
| 5 | placement | 0–16 | raw 8 = centre (high bits: random range on newer firmware) |
| 6 | frequency | 0–12 | 10 % steps, raw 6 = 0 % |
| state | | 0/1/2 | off / on / serve ball |

Official default ball: trajectory 92, spin 5, side 6, speed 12, place 8, frequency 6.

## Commands used by the app
| cmd | name | payload |
|---|---|---|
| 0x01 | device info | – (reply includes firmware major/minor) |
| 0x05 | get state | – (2 idle, 3 playing, 4 stopping, 10 error, 15 waiting for serve) |
| 0x22 | balls per minute | `[5…120]` |
| 0x25 | random flags | `[0]` = play in order |
| 0x27 | robot cycle | `[0, 40, 20]` = off (the app does its own timing) |
| 0x14 | load drill | `0x00` + 10 × `[state, 7-byte ball]`, unused slots zero |
| 0x20 | start | `[0x00]`, or `[0x02]` for wait-for-serve |
| 0x21 | stop | – |

**Never send 0x40–0x42** (bootloader / firmware update). `Frame.isForbidden` blocks them.

## Notifications
- `0x2C` ball event `[ball number (1-based), t_lo, t_hi, seq]`; `t = 0` means launching now. Drives the callouts.
- `0x07` robot fault `[code]`: 1 feed jam, 2 ball stuck, 3 overheat.

## Still to verify on our robot
- Which placement sign is the player's forehand (the app has a Mirror setting until we know).
- Good trajectory/speed values for backspin balls.
- Whether every launched ball produces a 0x2C event with `t = 0`.
