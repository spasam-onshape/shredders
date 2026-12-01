-- The workload suite with route_allasync back-pressure turned on.
local t = dofile("./workload/tests.lua")
t.s = function()
    for i=1,3 do
        nodestartdbg("mc-node" .. i .. " -m 2000 -t 2")
    end
    nodestartdbg("mc-proxy", "-m 1000 -t 4 -o proxy_config=/home/ubuntu/rlib/routelib.lua,proxy_arg=/home/ubuntu/conf/workload-bp/proxy-workload-bp.lua", 1)
end
return t
