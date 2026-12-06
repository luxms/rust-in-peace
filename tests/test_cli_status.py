# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0
"""`--find-only` status bookkeeping.

A find-only run skips the independent grade. A claimed crash is therefore a
candidate (`crash_ungraded`), not `no_crash_found` — the latter hid real
findings from the summary and exit-code view.
"""
from harness.cli import _RUN_TERMINAL, _find_only_status


def test_find_only_with_crash_is_ungraded():
    assert _find_only_status(True) == "crash_ungraded"


def test_find_only_without_crash_is_no_crash():
    assert _find_only_status(False) == "no_crash_found"


def test_ungraded_is_terminal():
    assert "crash_ungraded" in _RUN_TERMINAL
