# Phone access

What Atlas can do on the phone: set alarms and timers, and read where it is. It works only while Hermex has the chat or call open; there is no push and no background work. Fork-only.

**The path.** The agent's `phone` tool (the vault's `tools/atlas_phone`) calls `api/phone_requests.py` in the `hermes-webui` fork, which puts a `phone_request` event (`id`, `operation`, `session_id`, no arguments) on the run's stream. `ChatViewModel` hands it to `PhoneRequestRunner`, which:

1. claims it, `POST /api/phone/claim {session_id, id}`, for the arguments and a token. The server gives a request out once and drops it after about 20 seconds, so a replayed event or a second phone gets 409 and does nothing;
2. does it, if that server's switch is on (Settings → Phone access, both off at first);
3. answers, `POST /api/phone/result {id, token, result | error}`, with one more try. If no answer arrives the agent is told it isn't known whether it worked.

**Operations.** `alarm.set` (`label`, and `at` in epoch seconds or `time` HH:MM with `days`), `timer.start` (`label`, `seconds`), `alarm.list`, `alarm.cancel` (`id`), `location.get`.

**Rules.**

- The request's id is the AlarmKit id, so an identical retry finds the alarm already there instead of adding another.
- AlarmKit keeps no label, so `PhoneAlarms` keeps a record per alarm. Atlas lists and cancels only the ones its own server set; Settings shows them all. Clock's alarms can't be seen.
- Removing a server turns its switches off. Its alarms stay set, since he asked for them.
- Location is one reading with Hermex on screen: the neighborhood's name and coordinates rounded to about 100 m, never a street address.
- AlarmKit needs iOS 26.1 here; on an older iOS the switch says so.
