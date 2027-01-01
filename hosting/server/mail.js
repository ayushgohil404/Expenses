const nodemailer = require('nodemailer');

function mailConfigured() {
  const { BREVO_API_KEY, SMTP_HOST, SMTP_USER, SMTP_PASS } = process.env;
  return Boolean(BREVO_API_KEY || (SMTP_HOST && SMTP_USER && SMTP_PASS));
}

async function sendCode(email, code, sandbox = false) {
  const { BREVO_API_KEY, SMTP_HOST, SMTP_PORT = '587', SMTP_USER, SMTP_PASS,
    MAIL_FROM = 'ayushgohil7899@gmail.com' } = process.env;
  if (!/^\d{6}$/.test(code)) throw Error('Invalid signup code');
  const html = `<div style="max-width:480px;margin:auto;padding:28px;font:16px/1.6 Arial,sans-serif;color:#0d0e12;background:#fff">
    <strong style="font-size:21px;color:#2563eb">Monetra</strong>
    <h1 style="font-size:24px;margin:24px 0 8px">Verify your email</h1>
    <p>Enter this code in Monetra to finish creating your account.</p>
    <div style="background:#eaf0ff;text-align:center;padding:16px;font:bold 32px monospace;letter-spacing:5px">${code}</div>
    <p>Your code expires in 10 minutes. Never share it with anyone.</p>
    <p style="font-size:14px;color:#545966">If you didn’t request this code, you can ignore this email.</p>
  </div>`;
  const subject = 'Verify your Monetra email';
  const text = 'Your Monetra signup code is ' + code +
    '. It expires in 10 minutes. Never share this code. If you did not request it, ignore this email.';
  if (BREVO_API_KEY) {
    const response = await fetch('https://api.brevo.com/v3/smtp/email', {
      method: 'POST',
      headers: { 'api-key': BREVO_API_KEY.trim().replace(/^(?:--dart-define=)?BREVO_API_KEY=/,'').replace(/^["']|["']$/g,'').trim(), 'content-type': 'application/json' },
      body: JSON.stringify({
        ...(sandbox ? {headers:{'X-Sib-Sandbox':'drop'}} : {}),
        sender: { name: 'Monetra', email: MAIL_FROM },
        to: [{ email }], subject, textContent: text, htmlContent: html
      }),
      signal: AbortSignal.timeout(12000)
    });
    if (!response.ok) {
      console.error('Brevo delivery failed', response.status);
      const details=await response.json().catch(()=>({}));
      const reason=/unrecognized ip|authori[sz]e.*ip|ip address/i.test(details.message)
        ? 'sender-network' : response.status===401 ? 'sender-key' : response.status===403 ? 'sender-access' : 'provider';
      throw Object.assign(Error('Email delivery failed'),{reason});
    }
    return;
  }
  if (sandbox) throw Error('No sandbox');
  const transport = nodemailer.createTransport({
    host: SMTP_HOST, port: Number(SMTP_PORT), secure: SMTP_PORT === '465',
    requireTLS: true, auth: { user: SMTP_USER, pass: SMTP_PASS },
    connectionTimeout: 10000, socketTimeout: 15000
  });
  await transport.sendMail({
    from: { name: 'Monetra', address: MAIL_FROM }, to: { address: email, name: '' },
    subject, text, html
  });
}
module.exports = { mailConfigured, sendCode };
