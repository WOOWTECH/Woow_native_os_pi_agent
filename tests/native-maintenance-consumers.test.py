"""Verified frozen v4 npm package + owned transport fixtures; no SDK/host.

The package is the plugin lib/pins.sh pins (candidate-packages/<that version>), not a version written in this file:
a plugin bump that leaves one of the four patch scripts behind fails here instead of testing an older archive.
"""
import ast
import hashlib
import io
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import tarfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

def pin(name):
    """One value of lib/pins.sh, the single place that names the plugin build (so a new plugin is one edit there)."""
    found = re.findall(r"^" + name + r"=([^\s\"']+)$", (ROOT / "lib/pins.sh").read_text(), re.M)
    assert len(found) == 1, (name, found)
    return found[0]

PLUGIN_VERSION = pin("PIN_OMNIGENT_PLUGIN_VERSION")
ARCHIVE = ROOT / ("candidate-packages/woowtech-pi-omnigent-plugin-" + PLUGIN_VERSION + ".tgz")
ARCHIVE_SHA = pin("PIN_OMNIGENT_PLUGIN_SHA256")
NODE = shutil.which("node")
# Plugin 0.3.34, the oldest one the patches still list (test_legacy_warmup_remains), is no longer vendored: kit 0.2.20 took the
# older archives out of candidate-packages (their documents carried details of the maintainers' own machines). It is read from
# the commit of kit 0.2.19 (tag v0.2.19), as tests/plugin-patch-coverage.mjs reads the older plugins, and checked by its sha256;
# this suite already needs the kit's history (test_legacy_warmup_remains reads older scripts with git show).
LEGACY_COMMIT = "ac3c0345c992203a04c09c7ebc56b6d1d0b25a89"
LEGACY_MEMBER = "candidate-packages/woowtech-pi-omnigent-plugin-0.3.34.tgz"
LEGACY_SHA = "e9e80783881f8a036cbf922d2f50fad860dac3bd23e170dda768ab3c56107945"
PATCHES = ("darwin", "session-home", "host-name-guard", "model-options-hook")

class Consumers(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="native-consumer-")
        self.addCleanup(self.temp.cleanup)
        self.base = Path(self.temp.name)

    def fixture(self, name="plugin", version=PLUGIN_VERSION):
        p = self.base / name
        if version != "0.3.34":
            raw, expected = ARCHIVE.read_bytes(), ARCHIVE_SHA
        else:
            raw, expected = subprocess.check_output(["git", "show", f"{LEGACY_COMMIT}:{LEGACY_MEMBER}"], cwd=ROOT), LEGACY_SHA
        self.assertEqual(hashlib.sha256(raw).hexdigest(), expected)
        p.mkdir()
        with tarfile.open(fileobj=io.BytesIO(raw), mode="r:gz") as archive:
            for member in archive.getmembers():
                self.assertTrue(member.isfile() and member.name.startswith("package/"))
                rel = Path(member.name.removeprefix("package/"))
                self.assertFalse(rel.is_absolute() or ".." in rel.parts)
                target = p / rel
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(archive.extractfile(member).read())
                target.chmod(member.mode)
        value = json.loads((p / "package.json").read_text())
        if value["version"] != version:  # unknown-version negative only
            value["version"] = version
            (p / "package.json").write_text(json.dumps(value))
        return p

    def apply(self, p, patch):
        r = subprocess.run([NODE, str(ROOT / "rootfs/bin" / ("omnigent-plugin-" + patch + "-patch.mjs")), str(p)], capture_output=True, text=True, timeout=10)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        return r.stdout

    def test_pinned_plugin_is_vendored_and_listed_by_every_patch(self):
        # tests/plugin-patch-coverage.mjs: every script lists the pinned plugin and every vendored one, applies to each
        # without skipping or warning, and a second run changes nothing. A version missing from a list fails here.
        self.assertTrue(ARCHIVE.is_file(), f"lib/pins.sh pins plugin {PLUGIN_VERSION}: vendor {ARCHIVE.name}")
        r = subprocess.run([NODE, str(ROOT / "tests/plugin-patch-coverage.mjs"), "--root", str(ROOT)], capture_output=True, text=True, timeout=300)
        failed = [line for line in r.stdout.splitlines() if line.startswith("no ")]
        self.assertEqual((r.returncode, failed), (0, []), r.stdout + r.stderr)
        self.assertRegex(r.stdout, r"SUMMARY passed=[1-9][0-9]* failed=0 skipped=0")

    def test_pinned_plugin_is_patched_not_skipped(self):
        p = self.fixture()
        for which in PATCHES:
            out = self.apply(p, which)
            self.assertNotRegex(out, r"SKIPPING|WARN:", f"{which} did not apply to the pinned plugin {PLUGIN_VERSION}: {out}")
            self.assertIn("patched", out, f"{which} printed nothing about patching the pinned plugin {PLUGIN_VERSION}: {out}")
        for which in PATCHES:
            self.assertRegex(self.apply(p, which), r"already patched", f"{which}: a second run must report 'already patched'")

    def test_new_shape_composes_in_both_orders_and_is_idempotent(self):
        for index, order in enumerate((PATCHES, tuple(reversed(PATCHES)))):
            with self.subTest(order=order):
                p = self.fixture(str(index))
                for patch in order:self.apply(p, patch)
                installer = (p / "src/installer.mjs").read_text()
                adapter = (p / "src/omnigent.py").read_text()
                common = (p / "src/common.mjs").read_text()
                self.assertIn("model-options-hook (Woow native installer)", installer)
                self.assertIn("uv-constraints (Woow native installer)", installer)
                self.assertNotIn("first-launch (Woow native installer)", installer)
                self.assertIn("session-home (Woow native installer)", adapter)
                self.assertIn("self.guard_host_name(server)", adapter)
                self.assertIn("no-proc-no-verdict (Woow native installer)", adapter)
                self.assertIn("flock-path-fallback (Woow native installer)", common)
                before = {x: (p / "src" / x).read_bytes() for x in ("installer.mjs", "omnigent.py", "common.mjs", "issues.mjs")}
                for patch in reversed(order):self.apply(p, patch)
                self.assertEqual(before, {x: (p / "src" / x).read_bytes() for x in before})
                compile(adapter, "fixture-adapter", "exec")
                for file in ("installer.mjs", "common.mjs", "issues.mjs"):
                    r = subprocess.run([NODE, "--check", str(p / "src" / file)], capture_output=True, text=True)
                    self.assertEqual(r.returncode, 0, r.stderr)

    def test_unknown_version_is_unchanged(self):
        for which in PATCHES:
            p = self.fixture(which, version="9.9.9")
            before = {x.name:x.read_bytes() for x in (p / "src").iterdir() if x.is_file()}
            self.assertIn("SKIPPING", self.apply(p, which))
            self.assertEqual(before,{x.name:x.read_bytes() for x in (p / "src").iterdir() if x.is_file()})

    def test_modern_shape_drift_is_refused(self):
        for which in PATCHES:
            p = self.fixture(which)
            target=p / "src" / ("installer.mjs" if which=="model-options-hook" else "omnigent.py")
            source=target.read_text().replace("maintenancePreservation = await maintenance", "maintenancePreservation = await other") if which=="model-options-hook" else target.read_text().replace("launch = self.require_maintenance_preservation()", "launch = other()")
            target.write_text(source)
            before={x.name:x.read_bytes() for x in (p / "src").iterdir() if x.is_file()}
            self.assertIn("SKIPPING",self.apply(p,which))
            self.assertEqual(before,{x.name:x.read_bytes() for x in (p / "src").iterdir() if x.is_file()})

    def test_legacy_warmup_remains(self):
        p=self.fixture(version="0.3.34")
        baseline=self.fixture("legacy-baseline",version="0.3.34")
        for which in PATCHES:
            self.apply(p,which)
            name="omnigent-plugin-"+which+"-patch.mjs"
            script=self.base/name
            script.write_bytes(subprocess.check_output(['git','show','a1149879db6644c193625472bf647af5871d6ffa:rootfs/bin/'+name],cwd=ROOT))
            result=subprocess.run([NODE,str(script),str(baseline)],capture_output=True,text=True,timeout=10)
            self.assertEqual(result.returncode,0,result.stdout+result.stderr)
        def snapshot(path):
            return {str(f.relative_to(path)):(f.read_bytes(),f.stat().st_mode & 0o777)
                    for f in (path/'src').rglob('*') if f.is_file()}
        now,then=snapshot(p),snapshot(baseline)
        # One block differs on purpose: since 0.2.18 the hook runs the first-run patch for Antigravity as well
        # (tests/model-options-hook.sh). Everything around it is what the older scripts leave.
        hook=re.compile(rb"        // model-options-hook \(Woow native installer\).*?(?=        discovery = \{ \.\.\.blankDiscovery\(\))",re.S)
        # And the wording of the comment inside the uv-constraints edit: the older scripts wrote "sets this on Intel
        # Macs", since 0.2.19 the variable is set everywhere and both scripts that make the edit say so. The edit
        # itself (the line that passes --constraints) must still be there, once, in both.
        comment=re.compile(rb"      // uv-constraints \(Woow native installer\):[^\n]*\n(?:      //[^\n]*\n)*(?=      if \(env\.PI_OMNIGENT_UV_CONSTRAINTS\))")
        for value in (now,then):
            text,mode=value["src/installer.mjs"]
            text,count=hook.subn(b"",text)
            self.assertEqual(count,1)
            text,count=comment.subn(b"      // uv-constraints: comment text differs on purpose\n",text)
            self.assertEqual(count,1)
            self.assertEqual(text.count(b"args.push('--constraints', env.PI_OMNIGENT_UV_CONSTRAINTS)"),1)
            value["src/installer.mjs"]=(text,mode)
        self.assertEqual(now,then)
        self.assertIn("first-launch (Woow native installer)",(p/"src/installer.mjs").read_text())

    def test_guard_auth_identity_signal_methods_unchanged(self):
        p=self.fixture()
        original=ast.parse((p/"src/omnigent.py").read_text())
        for which in PATCHES:self.apply(p,which)
        after=ast.parse((p/"src/omnigent.py").read_text())
        def methods(tree):
            return {x.name:ast.dump(x,include_attributes=False) for c in tree.body if isinstance(c,ast.ClassDef) and c.name=="Plugin" for x in c.body if isinstance(x,ast.FunctionDef)}
        before,now=methods(original),methods(after)
        self.assertEqual(set(now),set(before)|{"guard_host_name"})
        for name in before:
            if name not in ("ensure_host","resume"):self.assertEqual(before[name],now[name],name)
        # Remove only the reviewed additions; every original statement, guard,
        # lock and spawn must then have its original AST in these two methods.
        class NativeAdditions(ast.NodeTransformer):
            def __init__(self):self.home=self.name=self.proc=0
            def visit_If(self,node):
                if ast.unparse(node.test)=='os.environ.get(\'PI_AGENT_SESSION_HOME\')':
                    self.home+=1
                    return None
                return self.generic_visit(node)
            def visit_Expr(self,node):
                if ast.unparse(node.value)=='self.guard_host_name(server)':
                    self.name+=1
                    return None
                return self.generic_visit(node)
            def visit_BoolOp(self,node):
                node=self.generic_visit(node)
                kept=[v for v in node.values if ast.unparse(v)!="Path('/proc/self').exists()"]
                self.proc+=len(node.values)-len(kept)
                node.values=kept
                return node
        remove=NativeAdditions()
        normalized=methods(remove.visit(after))
        self.assertEqual((remove.home,remove.name,remove.proc),(1,1,1))
        for name in ('ensure_host','resume'):self.assertEqual(before[name],normalized[name],name)
        with tarfile.open(ARCHIVE,"r:gz") as tf:
            self.assertEqual((p/"src/maintenance_preservation.py").read_bytes(),tf.extractfile("package/src/maintenance_preservation.py").read())

    def test_real_installer_transport_order_and_refusal(self):
        p=self.fixture()
        self.apply(p,"darwin");self.apply(p,"model-options-hook")
        state=self.base/"state"; (state/"bin").mkdir(parents=True)
        (state/"bin/omnigent-apply-patches.py").write_text("# marker never executed")
        for mode in ("fresh","force"):
            for ambient in ('hardlink','clone','copy','unset'):
                for scenario in ("ok","patches-fails","patches-throws","guard-fails","guard-throws"):
                    with self.subTest(mode=mode,ambient=ambient,scenario=scenario):
                        r=subprocess.run([NODE,str(ROOT/"tests/native-maintenance-install-driver.mjs"),str(p),str(state),mode,scenario,ambient],capture_output=True,text=True,timeout=10)
                        self.assertEqual(r.returncode,0,r.stderr)
                        value=json.loads(r.stdout)
                        self.assertEqual(value['events'],['discover','uv','patches','discover','maintenance'])
                        self.assertEqual('--force' in value['installs'][0],mode=='force')
                        self.assertIn('--constraints',value['installs'][0])
                        self.assertEqual(value['installLinkModes'],['copy'])
                        self.assertEqual(value['ambientLinkMode'],None if ambient=='unset' else ambient)
                        self.assertTrue(value['callerEnvUnchanged'])
                        self.assertEqual(value['ok'],not scenario.startswith('guard-'))
                        self.assertEqual(value['maintenance']['ok'],not scenario.startswith('guard-'))
        # An owned mutation of the new package proves that copy-mode assertions
        # fail independently of an otherwise successful synthetic guard receipt.
        installer=p/'src/installer.mjs';text=installer.read_text()
        self.assertEqual(text.count("UV_LINK_MODE: 'copy'"),1)
        installer.write_text(text.replace("UV_LINK_MODE: 'copy'","UV_LINK_MODE: 'hardlink'"))
        r=subprocess.run([NODE,str(ROOT/'tests/native-maintenance-install-driver.mjs'),str(p),str(state),'fresh','ok','hardlink'],capture_output=True,text=True,timeout=10)
        self.assertNotEqual(r.returncode,0)
        self.assertIn('AssertionError',r.stderr)

    def test_real_adapter_ast_seams(self):
        p=self.fixture()
        for which in PATCHES:self.apply(p,which)
        for scenario in ('default-home','session-home','collision','takeover-online','name-unverifiable','first-refusal','final-refusal','identity-refusal'):
            with self.subTest(scenario=scenario):
                r=subprocess.run([sys.executable,'-B',str(ROOT/'tests/native-maintenance-adapter-fixture.py'),str(p),scenario],capture_output=True,text=True,timeout=10)
                self.assertEqual(r.returncode,0,r.stdout+r.stderr)
                self.assertEqual(json.loads(r.stdout)['scenario'],scenario)

if __name__ == "__main__":unittest.main(verbosity=2)
