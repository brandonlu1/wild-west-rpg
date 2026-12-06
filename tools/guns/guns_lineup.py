"""The sidearm lineup (round 5), in one list for renders and review:
Lone Shot, Sawbones, Schofield, Badlands .50, Last Rites, Golden Badlands."""
import guns_deagle
import guns_loneshot
import guns_sawbones
import guns_sidearms

_ALL = {e["key"]: e for m in (guns_loneshot, guns_sawbones, guns_sidearms, guns_deagle) for e in m.GUNS}
ORDER = ["LoneShot", "Sawbones", "Schofield", "BadlandsFifty", "LastRites", "GoldenBadlands"]
GUNS = [_ALL[k] for k in ORDER]
