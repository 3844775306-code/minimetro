"""Allow only the game's built-in records. No arbitrary files, labels or settings."""

from math import isfinite

CITIES = set("paper london paris newyork berlin tokyo shanghai chongqing hongkong wuhan guangzhou beijing".split())
PUZZLES = set("crossing orbit handover lean rush junction ridge reserve relay tide strait twins".split())
MEDALS = set("first hundred thousand loop served engineer transfer happy fares peak puzzles stars".split()) | CITIES
MODES = {
    "classic", "manager", "endless", "classic_endless_manager",
    "development", "development_manager", "development_endless", "development_endless_manager",
}
SCORE_LIMIT = 9_007_199_254_740_991
FIELDS = {
    "best": MODES,
    "map_best": {f"{mode}|{city}" for mode in MODES for city in CITIES},
    "campaigns": CITIES,
    "honors": MEDALS,
    "puzzle_stars": PUZZLES,
    "legacy_puzzle_stars": PUZZLES,
    "puzzle_best": PUZZLES,
    "legacy_puzzle_best": PUZZLES,
}
STARS = {"campaigns", "puzzle_stars", "legacy_puzzle_stars"}
SECONDS = {"puzzle_best", "legacy_puzzle_best"}


def merge(previous: dict, incoming: dict) -> dict:
    """Monotone merge, performed in the same database transaction as the update."""
    if not isinstance(incoming, dict) or not incoming.keys() <= FIELDS.keys():
        raise ValueError("records")
    result = {name: dict(values) for name, values in previous.items()}
    for field, values in incoming.items():
        if not isinstance(values, dict) or not values.keys() <= FIELDS[field]:
            raise ValueError("record keys")
        for name, value in values.items():
            if type(value) not in (int, float) or not 0 < value <= SCORE_LIMIT or not isfinite(value):
                raise ValueError("number")
            if field not in SECONDS:
                if value != int(value) or (field in STARS and value > 3):
                    raise ValueError("score")
                value = int(value)
            elif value > 31_536_000:
                raise ValueError("seconds")
            saved = result.setdefault(field, {})
            pick = min if field in SECONDS else max
            saved[name] = pick(saved.get(name, value), value)
    return result
