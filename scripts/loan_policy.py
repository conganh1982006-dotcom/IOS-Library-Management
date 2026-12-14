"""Library calendar days and VND. Both database adapters use these rules."""
from datetime import date, timedelta


class Conflict(ValueError):
    pass


def calendar_day(value):
    return date.fromisoformat(str(value))


def renewed_due(issued, current, expected, today, days):
    due = calendar_day(current)
    if due != calendar_day(expected):
        raise Conflict("due date changed; refresh the loan item")
    if today < calendar_day(issued):
        raise Conflict("renewal before checkout")
    if today > due:
        raise Conflict("overdue item cannot be renewed")
    return (due + timedelta(days=days)).isoformat()


def overdue_charge(due, today, tier_days, rate_first, rate_next):
    late = max(0, (today - calendar_day(due)).days)
    amount = min(late, tier_days) * rate_first + max(0, late-tier_days) * rate_next
    return late, amount
