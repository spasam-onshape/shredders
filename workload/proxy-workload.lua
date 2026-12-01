-- Rough model of a cache-invalidation proxy: clients send text deletes, the
-- proxy acks each one at once and fans it out in the background to several
-- remote pools (route_allasync), retrying failed children for a while.
-- Each mc-node stands in for one remote pool; tests.lua adds WAN-like
-- latency to nodes 2 and 3 and partitions node 1.
--
-- Loaded by routelib: memcached -o proxy_config=routelib.lua,proxy_arg=<this>
-- Needs a routelib with route_allasync registered (memcached-proxylibs #23)
-- and its retry option (#24). max_pending (#25, needs mcp.active_requests())
-- is set by ../workload-bp/proxy-workload-bp.lua.

require("nodes")

-- "node-ctrl.sh badreload mc-proxy pools" makes the next config load fail.
local bad = io.open("/tmp/badreload", "r")
if bad then
    local phase = bad:read("l")
    bad:close()
    if phase == "pools" then
        error("forced config error while loading the config")
    end
end

settings{
    active_req_limit = 100000,
}

pools{
    r1 = { backends = { node_rlib(1) } },
    r2 = { backends = { node_rlib(2) } },
    r3 = { backends = { node_rlib(3) } },
}

local fanout = {
    children = { "r1", "r2", "r3" },
    -- shorter than the partition in tests.lua, so some children are dropped
    retry = { retry_for = 30, max_inflight = 20000 },
}
-- mcp.active_requests() only exists in the worker VMs, so the config can't
-- detect it; workload-bp sets this global.
if WORKLOAD_MAX_PENDING then
    fanout.max_pending = WORKLOAD_MAX_PENDING
    fanout.pending_wait = 0.05
end

routes{
    default = route_allasync(fanout),
}
