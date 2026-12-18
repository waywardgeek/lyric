"""Shared structured IR graders for Chapters 8 and 9."""


def select(cases, *, classes):
    """Class fixtures have stable class- or counted- identifiers."""
    return [case for case in cases if case[0].startswith(('class-', 'counted-')) == classes]
