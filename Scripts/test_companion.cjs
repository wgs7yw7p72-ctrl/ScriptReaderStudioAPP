// Run with Node, Playwright, and Chrome. The test server accepts loopback requests only.
const { chromium } = require('playwright');
const { spawn } = require('node:child_process');
const assert = require('node:assert/strict');
const { once } = require('node:events');
const { randomUUID } = require('node:crypto');
const token = randomUUID();
const server = spawn('python3', ['-B', '-u', '-c', 
  'from server import create_server; import sys; s=create_server(port=0,pairing_token=sys.stdin.readline().strip()); print(s.server_port); s.serve_forever()'],
  { cwd: __dirname + '/../iPhonePWA', stdio: ['pipe','pipe','inherit'] });
server.stdin.end(token + '\n');

(async () => {
  let browser;
  try {
    const [port] = await Promise.race([once(server.stdout, 'data'), once(server, 'exit').then(() => { throw Error('Server failed to start') })]);
    browser = await chromium.launch({channel:'chrome',headless:true,args:['--mute-audio']});
    const page = await browser.newPage();
    const errors = [];
    page.on('pageerror', e => errors.push(e.message));
    await page.goto('http://127.0.0.1:' + port.toString().trim());
    await page.waitForSelector('#tokenCard:not(.hidden)');
    assert(await page.isDisabled('#btnGenerate'));
    await page.fill('#pairingTokenInput','invalid-test-token');
    await page.click('#connect');
    await page.waitForSelector('#connect:enabled');
    assert(await page.isDisabled('#btnGenerate'));
    await page.fill('#pairingTokenInput',token);
    await page.click('#connect');
    await page.waitForSelector('#btnGenerate:enabled');
    assert.equal(await page.locator('#voiceSelect option').count(),28);
    for (const [width,height] of [[320,568],[390,844],[844,390],[768,1024]]) {
      await page.setViewportSize({width,height});
      for (const theme of ['light','dark']) {
        await page.selectOption('#appearance',theme);
        for (const tab of ['Changer','Reader']) {
          await page.click('#tabBtn'+tab);
          assert(await page.evaluate(()=>document.documentElement.scrollWidth <= innerWidth),width+' '+theme+' '+tab);
          if (process.env.PREVIEW_DIR && width===390)
            await page.screenshot({path:process.env.PREVIEW_DIR+'/web'+tab+theme+'.png'});
        }
      }
    }
    await page.click('#btnLegal');
    await page.keyboard.press('Escape');
    assert(await page.locator('#btnLegal').evaluate(element => element === document.activeElement));
    await page.locator('#tabBtnReader').focus();
    await page.keyboard.press('ArrowRight');
    assert.equal(await page.getAttribute('#tabBtnChanger','aria-selected'),'true');
    await page.keyboard.press('Home');
    assert.equal(await page.getAttribute('#tabBtnReader','aria-selected'),'true');
    await page.fill('#scriptInput','A short sample.');
    await page.click('#btnGenerate');
    await page.waitForSelector('#btnGenerate:enabled',{timeout:60000});
    assert(await page.isEnabled('#btnDownload'),await page.textContent('#readerStatus'));
    const audio = await page.locator('#readerAudio').getAttribute('src');
    await page.click('#btnTestVoice');
    await page.waitForSelector('#btnGenerate:enabled',{timeout:60000});
    assert.equal(await page.locator('#readerAudio').getAttribute('src'), audio);
    assert.match(await page.textContent('#readerStatus'), /Voice sample/);
    const waiting = page.waitForEvent('download');
    await page.click('#btnDownload');
    const download = await waiting;
    assert.match(download.suggestedFilename(),/^A_short_sample_/);
    await page.click('#tabBtnChanger');
    await page.setInputFiles('#audioFileInput',await download.path());
    await page.waitForSelector('#btnPlayOriginal:enabled');
    await page.click('#tabBtnReader');
    await page.fill('#scriptInput','Revised.');
    assert(await page.isDisabled('#btnDownload'));
    await page.click('#btnClearLocal');
    await page.click('#tabBtnChanger');
    assert(await page.isEnabled('#btnPlayOriginal'));
    await page.click('#btnPlayProcessed');
    await page.click('#clearTake');
    assert(await page.isDisabled('#btnPlayProcessed'));
    assert.deepEqual(errors,[]);
    console.log('PASS pairing, 28 voices, 16 layouts, neural speech, audition, download, DSP and independent clearing');
  } finally {
    if (browser) await browser.close();
    server.kill();
  }
})().catch(e=>{console.error(e);process.exitCode=1});
