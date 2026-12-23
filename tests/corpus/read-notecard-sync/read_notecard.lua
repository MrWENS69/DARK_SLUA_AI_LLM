--[[ Original by Anna Salyx. - Nov 2025
    Released under Creative Commons Public Domain CC0
    https://creativecommons.org/publicdomain/zero/1.0/

     This is a barebones implementation for a synchronous note card reader
     using a coroutine to handle potential NAK occurances on read. As written
     it does not handle multiple NAK responses in a row and will not fall back
     to an asychronous reader method.

]]
     --[[ if the notecard name is going to be picked up by an INVENTORY_CHANGED event.accuracy
          or from a menu, set the ncName to nil (ncName = nil), otherwise supply the namee as shown on the next
          line]]
local ncName = "sample nc" -- your notecard name here
local currLineNo = nil  -- actual number will be set at the start of the coroutine
local totLines = nil
local rqKey = nil

--============================================================================================
local function test_notecard()
     if ll.GetInventoryType(ncName) == INVENTORY_NONE then return false else return true end
end

--++++++++++++++++++++++++++++++++++++++++++++++++++++++
--[[ The first time this function is called it will return the notecard line count
     any subsequent call later to clear a NAK condition the return will be ignored.
     If you want to to multiple NAK testing with a fall back to asynchronous Notecard
     reading, this  is where you would insert that code. ]]
local function nc_dServer(qKey, data)
     if qKey == rqKey then
          if totLines == 0 or not totLines then
               -- you do have force the data to a number here, it's not automatic.
               totLines = tonumber(data)
          end

          coroutine.resume(ncCo)

     end
end

--++++++++++++++++++++++++++++++++++++++++++++++++++++++
--[[ The heart of the routine is there.  The print lines are for feedback and
     print can be removed if desired.]]
local co_syncRead = function()
     print ("=====")
     local nxtLine = nil
     currLineNo = 1
     print(`Starting read for notecard: "{ncName}"`)
     print(`number of lines to read is: {totLines}`)

     while currLineNo <= totLines do
          nxtLine = ll.GetNotecardLineSync(ncName, currLineNo)

          if nxtLine ~= NAK and nxtLine ~= EOF then
               -- sample processing line. It only shows the first 10 characters for brevity.
               -- This is where you'd do your own processing of the data line read.
                print(`do things with line {currLineNo} > {string.sub(nxtLine,1, 10)} here`)
               currLineNo += 1
          elseif nxtLine == EOF then
--               print (`debug: got EOF {EOF}`)
               print(`Finished reading Notecard {ncName}`)
               currLineNo = totLines +1
          else
--               print("debug, got NAK")
               LLEvents:once("dataserver", nc_dServer)
               rqKey = ll.GetNumberOfNotecardLines(ncName)
               coroutine.yield()
          end
     end
     print(`==================`)
     print(`done with reading notecard: "{ncName}"`)
     LLEvents:on("touch_end", tStart)
end

--+++++++++++++++++++++++++++++++++++++++++++++++++++++
function tStart(evts)
--[[ a sample event function to start the reading process. Using a changed or on rez
     even function would be similar to this.  The basic flow is:
          1) to check for the validity of the notecard file,
          2) create the coroutine instance,
          3) and peform the data server function call to initiate the read process.
     ]]

     for _, evt in evts do
          if evt:getKey() == ll.GetOwner() then
               print("Welcome back friend")
               if not test_notecard() then
                    print(`so sorry, but the notecard named: "{ncName}" appears to be missing from object inventory.`)
                    print("I'm just going to exit now so you can look into that.")
                    return
               end
               LLEvents:off("touch_end", tStart)
               ncCo = coroutine.create(co_syncRead)
               LLEvents:on("dataserver", nc_dServer)
               rqKey = ll.GetNumberOfNotecardLines(ncName)
           else
--               print(`debug: I do not know you. {evt:getName()}. Please go away.`)
              ll.Say(0,`I do not know you. {evt:getName()}. Please go away.`)
               return
          end
     end
end

--++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++

LLEvents:on("touch_end", tStart)  --[[ at the time of this initial coding
                                       you need to use touch_end instead of touch_start
                                       touch_start has a "bug" in that when it's turned
                                       off then back in, the first touch after being
                                       turned back on will be silently ignored. touch_end
                                       does not have this problem.  This is supposed to be
                                       fixed "soon", per Harold Lindon.]]
