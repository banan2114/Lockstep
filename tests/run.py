"""Гоняет все *_test.lua в изолированных LuaJIT-рантаймах (os.exit не убивает раннер)."""
import glob
import os
import sys
from lupa.luajit21 import LuaRuntime


def map_lighting_failure_fixture():
    """Run the Roblox-independent Map.create integration fixture for map_test.lua."""
    runtime = LuaRuntime(unpack_returned_tuples=True)
    runtime.execute(
        r'''
        local Config = dofile("src/shared/Config.lua")
        local Map = dofile("src/server/Map.lua")
        local technologyWrites = 0
        local technologyProbeAttempted = false
        local lighting = setmetatable({
            FindFirstChildOfClass = function(self)
                if not technologyProbeAttempted then
                    technologyProbeAttempted = true
                    self.Technology = "Future"
                end
                return nil
            end,
        }, {
            __newindex = function(target, key, value)
                if key == "Technology" then
                    technologyWrites = technologyWrites + 1
                    error("Technology is read-only")
                end
                rawset(target, key, value)
            end,
        })
        local function mockInstance(className)
            local object = { ClassName = className }
            function object:SetAttribute(name, value)
                self[name] = value
            end
            function object:Destroy()
                self.destroyed = true
            end
            return object
        end
        local mockRuntime = {
            Instance = { new = mockInstance },
            Vector3 = {
                new = function(x, y, z)
                    return { x = x, y = y, z = z }
                end,
            },
            Color3 = {
                new = function(r, g, b)
                    return { r = r, g = g, b = b }
                end,
            },
            PhysicalProperties = {
                new = function()
                    return {}
                end,
            },
            Enum = {
                Material = setmetatable({}, {
                    __index = function(_, name)
                        return name
                    end,
                }),
                PartType = { Cylinder = "Cylinder" },
            },
            workspace = {
                FindFirstChild = function()
                    return nil
                end,
            },
            game = {
                GetService = function(_, name)
                    assert(name == "Lighting")
                    return lighting
                end,
            },
        }
        mockRuntime.print = function(line)
            mockRuntime.log = line
        end
        local result = Map.create(Config, mockRuntime)
        MAP_MOCK_PARTS = result.parts
        MAP_MOCK_LOG = mockRuntime.log
        MAP_MOCK_TECHNOLOGY_WRITES = technologyWrites
        '''
    )
    return (
        runtime.globals().MAP_MOCK_PARTS,
        runtime.globals().MAP_MOCK_LOG,
        runtime.globals().MAP_MOCK_TECHNOLOGY_WRITES,
    )


bad = 0
# Explicitly register the network stand so its threshold failures affect the suite.
test_files = sorted(set(glob.glob("tests/*_test.lua") + ["tests/netsim_test.lua"]))
for f in test_files:
    L = LuaRuntime(unpack_returned_tuples=True)
    L.execute("EXITED = nil; os.exit = function(c) EXITED = c or 0 end")
    try:
        if f == "tests/map_test.lua":
            map_parts, map_log, technology_writes = map_lighting_failure_fixture()
            os.environ["LOCKSTEP_MAP_MOCK_PARTS"] = str(map_parts)
            os.environ["LOCKSTEP_MAP_MOCK_LOG"] = map_log
            os.environ["LOCKSTEP_MAP_MOCK_TECHNOLOGY_WRITES"] = str(technology_writes)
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
