load "chronos.ring"

#========================
oWatch = new Chronos()
oWatch.reset()
nCount = 0
for i = 1 to 1000000  nCount += i next 
?  nCount
? nl + oWatch.elapsed()
oWatch.stop()
