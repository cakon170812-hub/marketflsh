
import runpy
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
fx = runpy.run_path(str(root / "fixture-engine" / "review" / "points-local-http-browser.fixture.py"))
driver = fx["fixture_driver"]
cmd = sys.argv[1]
if cmd == "prepare":
    fx["prepare_real_points_play"]()
elif cmd in {"low", "restore"}:
    # Disposable fixture only: create deterministic undersupply, then restore the initial custody for the legal pass test.
    driver("""
DO $d$ BEGIN
 IF current_database()<>'engine_guard_fixture' THEN RAISE EXCEPTION 'FIXTURE_ONLY';END IF;
 IF (SELECT count(*) FROM public.dfc_z16_table_diamond_wallet WHERE table_id=51 AND user_id='51000000-0000-0000-0000-000000000002' AND balance=OLD_BAL)<>1 THEN
  RAISE EXCEPTION 'Unexpected opening custody';
 END IF;
 UPDATE public.dfc_z16_table_diamond_wallet SET balance=NEW_BAL
 WHERE table_id=51 AND user_id='51000000-0000-0000-0000-000000000002' AND balance=OLD_BAL;
END $d$;
""".replace("NEW_BAL", "1.5" if cmd=="low" else "4").replace("OLD_BAL", "4" if cmd=="low" else "1.5"))
elif cmd == "settle":
    fx["prepare_real_points_settlement"]()
elif cmd == "verify-exit":
    fx["verify_actual_exit"]()
else:
    raise SystemExit("Unknown fixture stage")
