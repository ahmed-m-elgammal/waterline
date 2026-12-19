extends RefCounted
## Seconds are seconds.
##
## A deadline written in ticks changes length when someone tunes how fast a body walks. That is how a
## three-second queue wait became ten seconds and a two-minute idle timeout became six minutes forty
## the moment tick_hz moved from 10 to 3, with nothing in the rules file changing. So a duration a
## player experiences is written in seconds, and this is the only place it becomes ticks: one
## conversion to check instead of one per deadline.
##
## The other half of the rule is in the host: how often a snapshot is delivered is its own number and
## is never derived from tick_hz, because a snapshot interval that follows the simulation rate turns a
## tuning knob into a network change.

static func ticks_for_seconds(seconds: int, tick_hz: int) -> int:
	if tick_hz <= 0:
		return 0
	return maxi(0, int(ceil(float(maxi(0, seconds)) * float(tick_hz))))

static func seconds_for_ticks(ticks: int, tick_hz: int) -> int:
	if tick_hz <= 0:
		return 0
	return int(floor(float(maxi(0, ticks)) / float(tick_hz)))
