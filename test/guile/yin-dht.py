#!/usr/bin/env python3
"""Exercise the Guile Yin composition with separately owned durable stores."""
from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack
import os
from pathlib import Path
import re
import stat
import sys
import time

# Both host gates use the same prompt framing and subprocess cleanup.
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "gambit"))
import importlib

common = importlib.import_module("yin-dht-durable")
common.TIMEOUT = 7200
ADDRESS = common.ADDRESS
VALUE = r'\{:p2 "durable-guile", :count 7331\}'


class Session(common.Session):
    def __init__(self, *args, **kwargs):
        self.started = time.monotonic()
        super().__init__(*args, **kwargs)

    def identity(self):
        if not re.search(r"^jolt-target: guile$", self.err.read_text(), re.M):
            raise RuntimeError(f"{self.name}: wrong launcher identity; see {self.err}")

    def report_ready(self):
        print(f"{self.name}: ready after {time.monotonic() - self.started:.1f}s", flush=True)

    def reply(self, pattern):
        replies = re.compile(common.REPLIES.pattern.replace(common.VALUE, VALUE), re.M)
        while time.monotonic() < self.deadline:
            observed = replies.findall(self.output())
            if len(observed) > self.offset:
                value = observed[self.offset]
                self.offset += 1
                if re.fullmatch(pattern, value):
                    return value
                raise RuntimeError(f"{self.name}: expected {pattern!r}, got {value!r}")
            if self.process.poll() is not None:
                break
            time.sleep(0.1)
        raise RuntimeError(f"{self.name}: missing {pattern!r}; see {self.out} and {self.err}")


def settled_head(owner, directory):
    """A def's code-index publication drains on a LATER owner round, so the
    HEAD read immediately after the reply races it (the Gambit gate re-reads
    HEAD after shutdown for the same reason). Drive blank-line ticks — one
    deposited line is one owner round — until two reads agree; that stable
    manifest is the snapshot every later HEAD check compares against."""
    deadline = time.monotonic() + 120
    previous = None
    while time.monotonic() < deadline:
        head = (directory / "HEAD").read_bytes() if (directory / "HEAD").is_file() else None
        if head is not None and head == previous:
            return head
        previous = head
        owner.pump()
        time.sleep(0.5)
    raise RuntimeError(f"HEAD under {directory} never settled; see {owner.out}")


def file_store(launch, run):
    directory = run / "store"
    state = run / "state"
    scratch = run / "file-checks"
    scratch.mkdir()
    alias = run / "store-alias"
    alias.symlink_to(directory, target_is_directory=True)
    selected = f"file:{directory}"
    env = {"JOLT_YIN_DURABLE_SCRATCH": str(scratch),
           "JOLT_YIN_DURABLE_STORE": str(directory),
           "JOLT_YIN_DURABLE_ALIAS": str(alias)}
    with launch("file-owner", ["--dir", str(state), "--index-store", selected], env) as owner:
        owner.require_probe()
        owner.identity()
        owner.report_ready()
        address = owner.probe("put", ADDRESS)
        owner.probe("get", VALUE)
        owner.probe("write-new", ":write-new-ok")
        assert stat.S_IMODE((scratch / "exclusive-key").stat().st_mode) == 0o600
        owner.probe("realpath", ":alias-lock-realpath-ok")
        owner.probe("alias-lock", ":alias-lock-ok")
        owner.send("(def p2-file-witness 7331)\n")
        owner.reply(r"(?:'p2-file-witness|7331)")
        settled_head(owner, directory)
        # Each probe compares HEAD inside its own attempted write. Evaluating
        # the probe can then publish a legitimate new code-index manifest.
        owner.probe("precommit", ":write-new-precommit-ok")
        owner.probe("stale-temp", ":write-new-stale-temp-ok")
        head = settled_head(owner, directory)
        with launch("file-rival", ["--no-state", "--index-store", f"file:{alias}"]) as rival:
            rival.status(1)
            rival.identity()
            print(f"{rival.name}: refused after {time.monotonic() - rival.started:.1f}s", flush=True)
            assert "is locked by another process" in rival.output() + rival.err.read_text()
            assert (directory / "HEAD").read_bytes() == head
        owner.quit()
    head = common.read_head(directory)
    assert selected in (state / "state.edn").read_text()
    content = directory / "content.jing"
    valid_log = content.read_bytes()
    with content.open("ab") as log:
        log.write(b"\x00\x00")
    with launch("file-restart", ["--dir", str(state)]) as reader:
        reader.await_output(r"^yin> ")
        reader.report_ready()
        assert content.read_bytes() == valid_log
        reader.require_probe()
        reader.identity()
        reader.await_output(r"^state: resumed from ")
        reader.probe("recovered", re.escape(head))
        reader.probe("get", VALUE)
        reader.quit()
    print(f"guiledht-durable: file bytes {address}, HEAD {head}, state resume, alias lock, rival refusal, and prepublication failure", flush=True)


def dht_store(launch, run, restart):
    source_port, peer_port = common.reserve_ports()
    source_store, peer_store = run / "source", run / "peer"
    peer_options = ["--no-state", "--index-store", f"dht:{peer_store}"]
    state = run / "dht-state"
    source_options = ["--dir", str(state), "--index-store", f"dht:{source_store}"]
    ready = run / "witness.ready"
    key = run / "publisher.key"
    seed = "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60"
    public = "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"
    with os.fdopen(os.open(key, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as file:
        file.write(f'{{:version 1 :algorithm :ed25519 :seed "{seed}" :public "{public}"}}')
    source_options += ["--dht-key", str(key)]

    def networking(local, remote):
        return ["--dht-port", str(local), "--dht-peer", f"127.0.0.1:{remote}", "--dht-publish"]

    with ExitStack() as cleanup:
        peer = cleanup.enter_context(launch("peer", peer_options + networking(peer_port, source_port)))
        source = cleanup.enter_context(launch("source", source_options + networking(source_port, peer_port),
                                              {"JOLT_YIN_DURABLE_WITNESS": str(ready)}))
        for owner in (source, peer):
            owner.await_output(r"^(?:yin> )*dht: node .* listening on ")
            owner.identity()
            owner.report_ready()
        source.await_output(rf"^dht: names published here are signed by principal ed25519:{public} ")
        source.await_output(r"^(?:yin> )*dht: this host has no WebSocket listener: no head board, no token$")
        ready.touch()
        # Owners step the transport on deposited input; an idle REPL timer
        # does not reliably drive the exchange (the Gambit gate learned this
        # and ticks both nodes with blank lines — a blank line is one owner
        # round and publishes nothing). Tick until the witness fires and the
        # peer's content log carries the replicated digest.
        address = source.await_output_pumping(
            rf"^(?:yin> )*p2 durable witness ({ADDRESS})$", source)[1]
        peer.await_durable_blob(peer_store, address, source, peer)
        for owner in (source, peer):
            owner.require_probe()
            owner.probe("get", VALUE)
        source.probe("crypto", ":write-new-crypto-ok")
        source.send("(def p2-dht-witness 7331)\n")
        source.reply(r"(?:'p2-dht-witness|7331)")
        # The def's code index drains on the next owner round; drive it (and
        # the peer's half of any acknowledgment) with ticks so the HEAD the
        # restart phase recovers is already on disk before the nodes exit.
        source.await_output_pumping(r"^(?:yin> )*dht: published :segment/blake3-", source, peer)
        source.quit()
        peer.quit()
    if restart:
        head = common.read_head(source_store)
        assert f"dht:{source_store}" in (state / "state.edn").read_text()
        # Both writers have exited. The independent stores can restart
        # together, saving a cold source load within the gate watchdog.
        with ExitStack() as cleanup:
            source_reader = cleanup.enter_context(launch(
                "source-restart", source_options + networking(source_port, peer_port)))
            peer_reader = cleanup.enter_context(launch("peer-restart", peer_options))
            for reader in (source_reader, peer_reader):
                reader.await_output(r"^(?:yin> )")
                reader.report_ready()
                reader.require_probe()
                reader.identity()
                reader.probe("get", VALUE)
                if reader is source_reader:
                    reader.probe("recovered", re.escape(head))
                reader.quit()
        print(f"guiledht-durable: DHT bytes {address} on two fresh processes, source HEAD {head}", flush=True)
    else:
        print(f"guiledht: two UDP peers replicated {address} while idle, Jolt SHA-256 and Ed25519 KATs passed", flush=True)


def main(mode, guile, datomworld, scratch):
    run = Path(scratch).resolve()
    command = [guile, "--no-auto-compile", "-s", "test/guile/yin-dht-main.ss", datomworld]

    def launch(name, options, extra=None):
        cache = run / f"{name}-cache"
        cache.mkdir()
        env = dict(os.environ, GUILE_LOAD_COMPILED_PATH="", XDG_CACHE_HOME=str(cache))
        env.update(extra or {})
        return Session(run, name, command, common.REPO, env, options)

    if mode == "guiledht-durable":
        # The file and DHT scenarios use disjoint stores and owners. Overlap
        # their cold loads while each scenario still checks its own shutdown
        # before restarting. Each process has its own deadline from launch,
        # so a restart gets the same cold-load allowance as the first owner.
        with ThreadPoolExecutor(max_workers=1) as executor:
            file_result = executor.submit(file_store, launch, run)
            dht_store(launch, run, restart=True)
            file_result.result()
    else:
        dht_store(launch, run, restart=False)
    print(f"{mode}: PASS", flush=True)


if __name__ == "__main__":
    main(*sys.argv[1:])
