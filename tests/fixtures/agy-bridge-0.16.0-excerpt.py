"""Excerpt of omnigent 0.16.0, omnigent/harnesses/antigravity_native/bridge.py.

Only the function that omnigent-agy-onboarding-patch.py rewrites, copied verbatim, with the three
imports it needs. A test fixture: nothing imports it as part of Pi Agent.
"""

from __future__ import annotations

import contextlib
import json
from pathlib import Path


def _seed_isolated_agy_onboarding_marker(real_home: Path, iso_gemini: Path) -> None:
    """Seed the onboarding-complete marker so the first-run wizard never blocks.

    The user's real marker is preferred: it carries auth-flow state the
    synthetic default lacks (``enterpriseOnboardingComplete``,
    ``previousAuthMethod``), without which an enterprise/GCP login re-enters
    the first-run wizard and blocks TUI injection. The marker is intentionally
    re-written on every seed (unlike the guarded settings copy): it is a
    regenerable, non-secret wizard gate that agy does not meaningfully edit
    per-session, so the freshest real-home state always wins.

    The synthetic fallback (no real marker, e.g. a cleared agy cache) marks
    BOTH onboarding flows complete: the marker's only job here is suppressing
    an unhookable wizard on a headless launch, and ``enterpriseOnboardingComplete:
    false`` verifiably re-triggers the wizard for enterprise/GCP accounts.

    :param real_home: The user's real home directory.
    :param iso_gemini: The bridge-owned ``--gemini_dir`` being seeded.
    """
    onboarding = iso_gemini / "antigravity-cli" / "cache" / "onboarding.json"
    real_onboarding = real_home / ".gemini" / "antigravity-cli" / "cache" / "onboarding.json"
    with contextlib.suppress(OSError):
        if real_onboarding.is_file():
            onboarding.write_bytes(real_onboarding.read_bytes())
        else:
            onboarding.write_text(
                json.dumps(
                    {
                        "consumerOnboardingComplete": True,
                        "enterpriseOnboardingComplete": True,
                        "onboardingComplete": True,
                    },
                    sort_keys=True,
                )
                + "\n",
                encoding="utf-8",
            )
