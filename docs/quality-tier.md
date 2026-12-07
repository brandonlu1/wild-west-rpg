# Device quality tier

Each device runs at a quality tier, `low`, `medium` or `high`
(`Shared/Util/Quality.luau`, the one place systems read it). The client's
`DeviceMemory` picks the starting tier, which is also its ceiling: computers
high; phones, tablets and consoles medium; a graphics level the player set by
hand in Roblox's menu caps it, and it follows the slider. After a minute's
grace it checks memory every 5 seconds: over the tier's limit for 30 seconds,
one tier down; with plenty of room for 30 seconds, one back up, never past
the ceiling (`Quality.LIMITS` by kind of device, first guesses). Each step is
logged. Systems keep their own numbers per tier and read them with
`Quality.at({ low, medium, high })`: creature posing distances
(`RenderLod.DISTANCES`) and the townsfolk piece distance (`NpcLod.FAR`).
These cut drawing and posing work; memory itself is freed by Roblox's
streaming, which streams far parts out when a device runs low. Particles
already thin out with Roblox's graphics level. A player-facing setting waits
for the Settings screen. Test: `Quality_Test`.
