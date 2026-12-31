const nodemailer = require('nodemailer');

function mailConfigured() {
  const { BREVO_API_KEY, SMTP_HOST, SMTP_USER, SMTP_PASS } = process.env;
  return Boolean(BREVO_API_KEY || (SMTP_HOST && SMTP_USER && SMTP_PASS));
}

async function sendCode(email, code) {
  const { BREVO_API_KEY, SMTP_HOST, SMTP_PORT = '587', SMTP_USER, SMTP_PASS,
    MAIL_FROM = 'ayushgohil7899@gmail.com' } = process.env;
  const subject = 'Verify your Monetra email';
  const text = 'Your Monetra signup code is ' + code +
    '. It expires in 10 minutes. Never share this code. If you did not request it, ignore this email.';
  if (BREVO_API_KEY) {
    const response = await fetch('https://api.brevo.com/v3/smtp/email', {
      method: 'POST',
      headers: { 'api-key': BREVO_API_KEY, 'content-type': 'application/json' },
      body: JSON.stringify({
        sender: { name: 'Monetra', email: MAIL_FROM },
        to: [{ email }], subject, textContent: text
      }),
      signal: AbortSignal.timeout(12000)
    });
    if (!response.ok) throw Error('Email delivery failed');
    return;
  }
  const transport = nodemailer.createTransport({
    host: SMTP_HOST, port: Number(SMTP_PORT), secure: SMTP_PORT === '465',
    requireTLS: true, auth: { user: SMTP_USER, pass: SMTP_PASS },
    connectionTimeout: 10000, socketTimeout: 15000
  });
  await transport.sendMail({
    from: { name: 'Monetra', address: MAIL_FROM }, to: { address: email, name: '' },
    subject, text
  });
}
module.exports = { mailConfigured, sendCode };
