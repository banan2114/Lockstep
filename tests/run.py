"""Гоняет все *_test.lua в изолированных LuaJIT-рантаймах (os.exit не убивает раннер)."""
import glob, sys
from lupa.luajit21 import LuaRuntime

bad = 0
# Explicitly register the network stand so its threshold failures affect the suite.
test_files = sorted(set(glob.glob("tests/*_test.lua") + ["tests/netsim_test.lua"]))
for f in test_files:
    L = LuaRuntime(unpack_returned_tuples=True)
    L.execute("EXITED = nil; os.exit = function(c) EXITED = c or 0 end")
    try:
        L.globals()["SRC"] = open(f).read()
        L.execute("local fn, err = loadstring(SRC); if not fn then error(err) end; fn()")
    except Exception as e:
        bad += 1
        print("  FAIL " + f + " : " + str(e).split("\n")[0][:140])
        continue
    if L.globals().EXITED not in (0, None):
        bad += 1
        print("  FAIL " + f + " : exit " + str(L.globals().EXITED))
    else:
        print("  OK   " + f)
print("fail:", bad)
sys.exit(1 if bad else 0)
