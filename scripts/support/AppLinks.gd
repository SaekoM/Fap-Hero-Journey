class_name AppLinks
extends RefCounted

# Web addresses more than one screen opens, kept in one place so they cannot drift apart. Every screen
# that opens one asks before leaving the app (see JourneySelect._confirm_open_forum).

## Where new journeys come from: the community journey board. The catalogue's "Get More Journeys" card
## and Options → ABOUT → LINKS both open it.
const FORUM_URL: String = "https://discuss.eroscripts.com/c/software/journeys/45"
