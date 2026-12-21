-- SPDX-License-Identifier: GPL-3.0-or-later
-- Lua and presentation stay on the event thread. Only immutable checked
-- request/reply strings cross the thread boundary. Replacing a job drops its
-- continuation. Drain its in-flight reply before sending the latest request.
return function(platform)
  local job,running
  local function advance(current,reply)
    local ok,result=coroutine.resume(current.thread,reply)
    if not ok or coroutine.status(current.thread) == "dead" then
      job=nil
      current.done(ok,result)
    elseif not platform.request_async(result) then
      job=nil
      current.done(false,"Could not start the reader worker")
    else running=current end
  end
  local function start(task,done)
    job={thread=coroutine.create(function() return task(coroutine.yield) end),done=done}
    if not running then advance(job) end
  end
  local function poll()
    if not running then return end
    local reply=platform.poll_request()
    if reply == nil then return end
    local completed=running
    running=nil
    if job then advance(job,job == completed and reply or nil) end
  end
  return {start=start,poll=poll,cancel=function() job=nil end}
end
