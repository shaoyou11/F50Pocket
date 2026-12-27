from pathlib import Path
import subprocess, tempfile

script=Path("App/VoiceAdvanced.txt").read_text()
with tempfile.TemporaryDirectory() as folder:
    root=Path(folder)
    (root/'pcm').write_text('00-09: FE_ST_VOICE_C (*) :  : capture 1\n00-18: FE_ST_VOICE_PCM_P (*) :  : playback 1\n00-01: OTHER (*) :  : playback 1\n')
    (root/'audio_policy_configuration.xml').write_text('''<module>
    <devicePort type="AUDIO_DEVICE_IN_TELEPHONY_RX">
      <profile format="AUDIO_FORMAT_PCM_16_BIT"
               samplingRates="8000,16000"/>
    </devicePort>
    <devicePort type="AUDIO_DEVICE_OUT_TELEPHONY_TX"/>
    <route type="mix" sink="Telephony Tx"
           sources="voice_tx,incall_music"/>
    </module>''')
    script=script.replace('/proc/asound',folder).replace('/vendor/etc/',folder+'/').replace('/system/etc/',folder+'/').replace('/odm/etc/',folder+'/').replace('/dev/snd/',folder+'/').replace('[ -c "$dev" ]','[ -f "$dev" ]')
    for name in ('pcmC0D9c','pcmC0D18p'):
        (root/name).touch()
    output=subprocess.check_output(['sh'],input='getprop() { echo ums9632; }\n'+script,text=True,timeout=5)
    assert 'ACCESS pcmC0D9c both' in output and 'ACCESS pcmC0D18p both' in output
    assert 'RX declared' in output and 'TX declared' in output and 'OTHER' not in output
    assert 'sink="Telephony Tx" sources="voice_tx,incall_music"/>' in output and 'samplingRates="8000,16000"' in output
    print('PASS · 跨行路由、采样率、09/18 端点')
