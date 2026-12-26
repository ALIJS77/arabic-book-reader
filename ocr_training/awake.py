# keep the PC from sleeping (screen may go off) for at most N hours, or until nb/awake.stop appears
import ctypes,time,sys,os
s=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','nb','awake.stop'); end=time.time()+3600*float(sys.argv[1])
while time.time()<end and not os.path.exists(s): ctypes.windll.kernel32.SetThreadExecutionState(0x80000001); time.sleep(30)
ctypes.windll.kernel32.SetThreadExecutionState(0x80000000)
