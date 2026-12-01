-- Rough model of a cache-invalidation workload through the proxy; see
-- proxy-workload.lua for the route.
--
-- load: many mostly-idle client connections sending text deletes, two remote
-- pools behind WAN-like latency, with
--   steady    ~2k deletes/s from 600 connections
--   burst     steady plus 48 connections sending pipelined deletes flat out
--   partition steady, node 1 unreachable for 45s (longer than retry_for)
--   partburst burst + partition
--   reconn    partition + burst, clients reconnect every few requests
-- in two modes: "quiet" and "reload" (SIGHUP every second).
-- reloaderr: every other config load fails while SIGHUPs arrive every second.
-- Run it in its own invocation: a proxy that exits on it ends the run.

local keys = 1000000
local inv = { prefix = "/inv/", total_keys = keys }
local invpipe = { prefix = "/inv/", total_keys = keys, pipelines = 16 }

local timer_conf = { func = "timer_metaget", clients = 8, rate_limit = 500, init = true }
local timer_display = { func = "timer_display", clients = 1, rate_limit = 1, init = true }
local stat_conf = { func = "proxy_stat_sample", clients = 1, rate_limit = 1 }
local stat_arg = {
    stats = { "cmd_delete", "cmd_mg", "cmd_ms", "user_allasync_throttled",
              "user_retry_r1_retries", "user_retry_r1_recovered", "user_retry_r1_dropped",
              "user_retry_r2_retries", "user_retry_r2_dropped", "user_retry_r3_retries", "user_retry_r3_dropped" },
    track = { "user_retry_inflight", "active_req_limit", "buffer_memory_used", "vm_memory_kb", "vm_gc_runs" }
}
local statm_conf = { func = "stat_sample", clients = 1, rate_limit = 1 }
local statm_arg = {
    stats = { "proxy_conn_requests", "total_connections" },
    track = { "proxy_req_active", "proxy_request_failed_depth", "read_buf_count", "response_obj_count", "curr_connections" }
}

local function go(r, time)
    r:stats(timer_display)
    r:stats(timer_conf, { prefix = "/inv/" })
    r:stats(stat_conf, stat_arg)
    r:stats(statm_conf, statm_arg)
    r:stats({ func = "runner_watcher", custom = true }, { watchers = "proxyevents" })
    r:shred(time)
end

local function steady(r, reconn)
    r:work({ func = "runner_textdelete", clients = 600, rate_limit = 2000, init = true, reconn_every = reconn }, inv)
end

local function burst(r, reconn)
    r:work({ func = "runner_textdelete", clients = 48, rate_limit = 0, init = true, reconn_every = reconn }, invpipe)
end

local function partition(r)
    r:maint({ func = "runner_partition", clients = 1, rate_limit = 1 },
        { node = "mc-node1", start = 10, length = 45 })
end

local function modes(r)
    if r:key("mode") == "reload" then
        r:maint({ func = "runner_reload", clients = 1, rate_limit = 1 }, {})
    end
end

local function wan_on()
    nodectrl("delay mc-node2 40ms")
    nodectrl("delay mc-node3 80ms")
end

local function wan_off()
    nodectrl("clear mc-node2")
    nodectrl("clear mc-node3")
end

local test_load = {
    n = "load",
    w = function(r)
        return {}
    end,
    vn = "mode",
    v = { "quiet", "reload" },
    t = {
        { n = "steady",
          f = function(r)
            wan_on(); steady(r); modes(r); go(r, 60); wan_off()
          end
        },
        { n = "burst",
          f = function(r)
            wan_on(); steady(r); burst(r); modes(r); go(r, 60); wan_off()
          end
        },
        { n = "partition",
          f = function(r)
            wan_on(); steady(r); partition(r); modes(r); go(r, 90)
            nodectrl("unblock mc-node1"); wan_off()
          end
        },
        { n = "partburst",
          f = function(r)
            wan_on(); steady(r); burst(r); partition(r); modes(r); go(r, 90)
            nodectrl("unblock mc-node1"); wan_off()
          end
        },
        { n = "reconn",
          f = function(r)
            wan_on(); steady(r, 3); burst(r, 3); partition(r); modes(r); go(r, 90)
            nodectrl("unblock mc-node1"); wan_off()
          end
        },
    }
}

local test_reloaderr = {
    n = "reloaderr",
    w = function(r)
        return {}
    end,
    t = {
        { n = "pools",
          f = function(r)
            wan_on(); steady(r)
            r:maint({ func = "runner_reload", clients = 1, rate_limit = 1 }, {})
            r:maint({ func = "runner_badreload", clients = 1, rate_limit = 1, rate_period = 3000 },
                { node = "mc-proxy", phase = "pools", _c = 0 })
            go(r, 60)
            nodectrl("goodreload mc-proxy"); wan_off()
          end
        },
    }
}

return {
    s = function()
        for i=1,3 do
            nodestartdbg("mc-node" .. i .. " -m 2000 -t 2")
        end
        nodestartdbg("mc-proxy", "-m 1000 -t 4 -o proxy_config=/home/ubuntu/rlib/routelib.lua,proxy_arg=/home/ubuntu/conf/workload/proxy-workload.lua", 1)
    end,
    e = function()
        for i=1,3 do
            nodestop("mc-node" .. i)
        end
        nodestop("mc-proxy", 2)
        nodectrl("goodreload mc-proxy")
        nodectrl("unblock mc-node1")
        wan_off()
    end,
    t = {
        test_load,
        test_reloaderr,
    }
}
