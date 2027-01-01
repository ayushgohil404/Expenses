// Both providers share one authenticated reservation in api/ai.js.
function objectText(text) {
  if (typeof text !== 'string') return false;
  try {
    const parsed = JSON.parse(text);
    return parsed !== null && typeof parsed === 'object' && !Array.isArray(parsed)
      && Object.keys(parsed).length > 0;
  } catch { return false; }
}

function messagesFor(payload) {
  const instructions = payload.system_instruction?.parts?.map(p => p.text).join('\n') || '';
  const messages = [{role:'system', content: instructions + '\nReturn one JSON object only.'}];
  for (const turn of payload.contents) {
    if (turn.role !== 'user' || !Array.isArray(turn.parts) || !turn.parts.length) return null;
    const content = [];
    for (const part of turn.parts) {
      if (typeof part?.text === 'string') {
        content.push({type:'text',text:part.text});
      } else {
        const image = part?.inline_data;
        if (!['image/jpeg','image/png','image/webp'].includes(image?.mime_type)
            || typeof image.data !== 'string' || !/^[a-zA-Z0-9+/]+=*$/.test(image.data)) return null;
        content.push({type:'image_url',image_url:{url:'data:'+image.mime_type+';base64,'+image.data}});
      }
    }
    messages.push({role:'user',content});
  }
  return messages;
}

async function generate({model,payload,allowGroq}, env=process.env, post=fetch) {
  const gemini = env.GEMINI_API_KEY?.trim();
  const groq = allowGroq === true && env.GROQ_API_KEY?.trim();
  const headers = {'Content-Type':'application/json'};
  if (gemini) {
    try {
      const response = await post('https://generativelanguage.googleapis.com/v1beta/models/'+model+':generateContent',{
        method:'POST', headers:{...headers,'x-goog-api-key':gemini},
        body:JSON.stringify({contents:payload.contents,system_instruction:payload.system_instruction,
          generationConfig:{temperature:0.1,maxOutputTokens:2048,responseMimeType:'application/json'}}),
        signal:AbortSignal.timeout(groq ? 13000 : 26000)
      });
      const body = await response.json().catch(()=>null);
      const first = body?.candidates?.[0];
      // Do not retry safety refusals or invalid user input with another provider.
      if (body?.promptFeedback?.blockReason ||
          (first?.finishReason && !['STOP','MAX_TOKENS'].includes(first.finishReason))) {
        return {status:422};
      }
      if (response.ok) {
        const text = first?.content?.parts?.filter(p=>!p.thought).map(p=>p.text).join('');
        if (objectText(text)) return {status:200,result:body};
      } else if (response.status === 400 && body?.error?.details?.some(d=>d.reason==='API_KEY_INVALID') !== true) {
        return {status:400};
      }
    } catch { /* Timeout or connection failure. Never log prompts or credentials. */ }
  }
  if (!groq) return {status:503};
  const messages = messagesFor(payload);
  if (!messages) return {status:400};
  try {
    const response = await post('https://api.groq.com/openai/v1/chat/completions',{
      method:'POST',headers:{...headers,Authorization:'Bearer '+groq},
      body:JSON.stringify({model:env.GROQ_MODEL?.trim() || 'qwen/qwen3.8-27b',
        messages,temperature:0.1,max_completion_tokens:2048,response_format:{type:'json_object'}}),
      signal:AbortSignal.timeout(gemini ? 12000 : 25000)
    });
    if (!response.ok) return {status:503};
    const choice = (await response.json()).choices?.[0];
    const text = choice?.message?.content;
    if (choice?.finish_reason === 'stop' && objectText(text)) {
      return {status:200,result:{candidates:[{finishReason:'STOP',content:{parts:[{text}]}}]}};
    }
  } catch { /* Return a generic failure to the client. */ }
  return {status:503};
}
module.exports={generate};
