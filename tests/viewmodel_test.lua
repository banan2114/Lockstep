local Config = dofile("src/shared/Config.lua")
local Viewmodel = dofile("src/shared/Viewmodel.lua")
local pass, fail = 0, 0
local function check(name, condition)
    if condition then
        pass = pass + 1
    else
        fail = fail + 1
        print("  FAIL " .. name)
    end
end
local view = Config.View
local back, kick = Viewmodel.recoil(4, 0, view)
check("recoil reaches configured peak on tick four", math.abs(back - 0.28) < 1e-9 and math.abs(kick - 3.5) < 1e-9)
local returnedBack, returnedKick = Viewmodel.recoil(12, 0, view)
check("recoil returns exactly to zero by tick twelve", returnedBack == 0 and returnedKick == 0)
local beforeStart = Viewmodel.recoil(-1, 0, view)
check("recoil has no negative-age kick", beforeStart == 0)
local idle = Viewmodel.recoil(10, nil, view)
check("idle has no recoil", idle == 0)
local sway = Viewmodel.idleSway(16, 64, view.IdleSwayPeriodSeconds, view.IdleSwayDegrees)
check("idle sway remains within configured degrees", math.abs(sway) <= 0.6)
check("bob is exactly zero while standing still", Viewmodel.bob(0, 3, view.BobSpeedPerCycle, view.BobAmplitude) == 0)
local bob = Viewmodel.bob(4, 0.25, view.BobSpeedPerCycle, view.BobAmplitude)
check("bob reaches amplitude at configured speed", math.abs(bob - view.BobAmplitude) < 1e-9)
local dropped = Viewmodel.reload(10, 10, 12, view)
check("reload starts with visible magazine", dropped.active and dropped.magazineVisible)
local lockedEmpty = Viewmodel.reload(20, 10, 0, view)
check("empty magazine holds the slide back during reload", lockedEmpty.slideZ == view.EmptySlideBack)
local removed = Viewmodel.reload(view.ReloadDropTicks + 10, 10, 12, view)
check("new magazine appears after configured drop ticks", not removed.magazineVisible and removed.replacementVisible)
local insert = Viewmodel.reload(view.ReloadInsertEndTick + 10, 10, 12, view)
check("replacement magazine inserts before slide rack", insert.replacementVisible and insert.replacementY == 0)
local rack = Viewmodel.reload(view.ReloadRackStartTick + view.ReloadRackTicks / 2 + 10, 10, 12, view)
check("slide reaches rear during reload rack", rack.slideZ == view.ReloadSlideDistance)
local finished = Viewmodel.reload(view.ReloadTicks + 10, 10, 12, view)
check("reload animation ends on configured tick", not finished.active and finished.magazineVisible)
local empty = Viewmodel.reload(300, nil, 0, view)
check("empty magazine leaves slide locked back", empty.slideZ == view.EmptySlideBack)
check("viewmodel scale clamps to one at FOV 90", view.Fov == 90 and Viewmodel.clampScale(2, view) == 1.0)
check(
    "viewmodel uses lower-right forward offset",
    view.ViewmodelOffset[1] == 0.55 and view.ViewmodelOffset[2] == -0.45 and view.ViewmodelOffset[3] == -1.35
)
print(string.format("viewmodel: %d ok, %d fail", pass, fail))
os.exit(fail == 0 and 0 or 1)
