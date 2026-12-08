"""Excerpt of omnigent 0.16.0, omnigent/harnesses/antigravity_native/bridge.py.

Only the function that omnigent-agy-onboarding-patch.py rewrites, copied verbatim, with the three
imports it needs. A test fixture: nothing imports it as part of Pi Agent.
"""

from __future__ import annotations

import contextlib
import json
from pathlib import Path


def _real_agy_onboarding_is_complete(path) -> bool:
    """Pi Agent patch: whether the user's real marker may seed an isolated Gemini dir.

    agy writes this file when its first-run wizard STARTS, every flag false, and flips the flags only
    when the wizard is finished. A first run that stopped early (a login abandoned at the colour-scheme
    screen, or a non-interactive ``agy`` run before the first interactive one) leaves a marker that is
    present, valid and says "not onboarded". Copying it makes agy open its wizard in every session's
    isolated dir, and a host-spawned launch cannot answer it. Reuse the real marker only when agy itself
    recorded onboarding as complete; otherwise the caller writes the synthetic marker, exactly as when
    the file is absent. This decides which of two marker files a session starts from; it accepts no
    terms and no data-use choice for anyone.
    """
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return False
    return isinstance(data, dict) and data.get("onboardingComplete") is True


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
        if _real_agy_onboarding_is_complete(real_onboarding):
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
