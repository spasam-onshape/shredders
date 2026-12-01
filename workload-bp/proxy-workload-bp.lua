-- workload/proxy-workload.lua with route_allasync back-pressure (max_pending,
-- per worker thread). Needs a memcached with mcp.active_requests().
WORKLOAD_MAX_PENDING = 5000
dofile("/home/ubuntu/conf/workload/proxy-workload.lua")
