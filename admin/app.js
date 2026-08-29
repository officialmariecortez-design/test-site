(()=>{
const $=s=>document.querySelector(s), $$=s=>[...document.querySelectorAll(s)];
const esc=v=>String(v??'').replace(/[&<>"']/g,m=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#039;'}[m]));
const configs={
 news:{title:'TCC News',resource:'news',fields:[
  ['title','Title','input'],['excerpt','Excerpt','textarea'],['content','Content','textarea'],['image_url','Featured image URL','input'],['published','Published','check']
 ],cols:['title','published','created_at']},
 prophetic:{title:'Prophetic Room',resource:'prophetic_words',fields:[
  ['title','Title','input'],['content','Content','textarea'],['scripture','Scripture','input'],['image_url','Image URL','input'],['published','Published','check']
 ],cols:['title','scripture','published']},
 events:{title:'Events',resource:'events',fields:[
  ['title','Title','input'],['description','Description','textarea'],['location','Location','input'],['date','Date / time','input']
 ],cols:['title','date','location']},
 sermons:{title:'Sermons',resource:'sermons',fields:[
  ['title','Title','input'],['speaker','Speaker','input'],['date','Date','input'],['video_url','Video URL','input'],['description','Description','textarea']
 ],cols:['title','speaker','date']},
 announcements:{title:'Announcements',resource:'announcements',fields:[
  ['title','Title','input'],['body','Announcement','textarea']
 ],cols:['title','created_at']},
 ministries:{title:'Ministries',resource:'departments',fields:[
  ['name','Name','input'],['description','Description','textarea'],['icon','Icon','input'],['contact_email','Contact email','input'],['display_order','Display order','number'],['is_active','Active','check']
 ],cols:['name','display_order','is_active']},
 gallery:{title:'Gallery Photo',resource:'gallery',fields:[
  ['caption','Caption','input'],['category','Category','select-category'],['display_order','Display order','number'],['is_active','Visible','check']
 ],cols:[]}
};
const resourceMap={news:'news',prophetic:'prophetic_words',events:'events',sermons:'sermons',announcements:'announcements',ministries:'departments',prayers:'prayer_requests',messages:'visitors',subscribers:'subscribers',giving:'giving_records',gallery:'gallery'};
let cache={};

function toast(msg,type='success'){
 const t=$('#toast');if(!t)return;t.textContent=msg;t.className=`toast show ${type}`;
 clearTimeout(toast.timer);toast.timer=setTimeout(()=>t.className='toast',3000);
}
async function api(resource,method='GET',body=null){
 const token=await TCCAdmin.token();
 if(!token) throw Error('Your admin session has expired. Please sign in again.');
 const opt={method,headers:{Authorization:`Bearer ${token}`}};
 if(body){opt.headers['Content-Type']='application/json';opt.body=JSON.stringify(body)}
 const r=await fetch(`/api/admin?resource=${encodeURIComponent(resource)}`,opt);
 let d={};try{d=await r.json()}catch(_){}
 if(!r.ok)throw Error(d.error||`Request failed (${r.status})`);
 return d;
}
function showLogin(message=''){
 let x=$('#tccLogin');
 if(x){if(message)$('#tccLoginMsg').textContent=message;return}
 x=document.createElement('div');x.id='tccLogin';
 x.style='position:fixed;inset:0;background:#07111F;z-index:99999;display:grid;place-items:center;padding:20px';
 x.innerHTML=`<div class="login-card"><h1 class="login-brand">TCC ADMIN</h1><p class="login-sub">Sign in to the Christocentric Church control center.</p>
 <form id="tccLoginForm"><div class="field"><label>Email</label><input name="email" type="email" required autocomplete="username" placeholder="Admin email"></div>
 <div class="field"><label>Password</label><input name="password" type="password" required autocomplete="current-password" placeholder="Password"></div>
 <button class="btn gold" type="submit">SIGN IN</button><div id="tccLoginMsg" style="color:#A9C7EA;margin-top:12px;line-height:1.5"></div></form></div>`;
 document.body.appendChild(x);
 $('#tccLoginForm').onsubmit=async e=>{
  e.preventDefault();const f=e.currentTarget,b=f.querySelector('button');b.disabled=true;b.textContent='SIGNING IN…';
  try{await TCCAdmin.login(f.email.value,f.password.value);x.remove();await boot()}catch(err){$('#tccLoginMsg').textContent=err.message;b.disabled=false;b.textContent='SIGN IN'}
 };
 if(message)$('#tccLoginMsg').textContent=message;
}
function go(p){
 if(!$('#'+p))p='dashboard';
 $$('.page').forEach(x=>x.classList.remove('active'));$('#'+p).classList.add('active');
 $$('.nav button').forEach(x=>x.classList.toggle('active',x.dataset.p===p));
 const names={dashboard:'Dashboard',analytics:'Analytics',hero:'Hero & About',news:'TCC News',prophetic:'Prophetic Room',live:'Live Control',events:'Events',sermons:'Sermons',announcements:'Announcements',ministries:'Ministries',gallery:'Gallery & Media',prayers:'Prayer Requests',messages:'Contact Messages',subscribers:'Subscribers',giving:'Giving',settings:'Church Settings',admins:'Administrators'};
 $('#title').textContent=names[p]||p;
 history.replaceState(null,'','#'+p);
 load(p);
 if(innerWidth<=900){$('#side').classList.remove('open');$('#scrim').classList.remove('open')}
}
function table(rows,page,filter=''){
 const el=$(`#table-${page}`);if(!el)return;
 const c=configs[page];cache[page]=rows;
 const q=filter.trim().toLowerCase();
 const filtered=q?rows.filter(r=>Object.values(r).some(v=>String(v??'').toLowerCase().includes(q))):rows;
 if(!filtered.length){el.innerHTML='<div class="empty">'+(rows.length?'No records match your search.':'No records yet. Use the button above to create one.')+'</div>';return}
 el.innerHTML=`<div class="table-wrap"><table><thead><tr>${c.cols.map(k=>`<th>${esc(k.replaceAll('_',' '))}</th>`).join('')}<th>Actions</th></tr></thead><tbody>`+
 filtered.map(r=>`<tr>${c.cols.map(k=>`<td>${esc(r[k])}</td>`).join('')}<td><button class="btn" data-edit="${esc(r.id)}">Edit</button> <button class="btn danger" data-del="${esc(r.id)}">Delete</button></td></tr>`).join('')+
 '</tbody></table></div>';
 $$(`#table-${page} [data-edit]`).forEach(b=>b.onclick=()=>openEditor(page,b.dataset.edit,rows.find(r=>r.id===b.dataset.edit)));
 $$(`#table-${page} [data-del]`).forEach(b=>b.onclick=async()=>{
  if(!confirm('Delete this record?'))return;
  try{await api(c.resource,'DELETE',{id:b.dataset.del});toast('Deleted successfully');await loadContent(page)}catch(e){toast(e.message,'error')}
 });
}
async function loadContent(page){
 const el=$(`#table-${page}`);if(el)el.innerHTML='<div class="loading">Loading…</div>';
 try{const d=await api(configs[page].resource);table(d.items||[],page)}catch(e){if(el)el.innerHTML=`<div class="errorbox">${esc(e.message)}</div>`}
}
function openEditor(page,id,row={}){
 const c=configs[page],m=$('#modal'),f=$('#editor');if(!m||!f)return;
 $('#modalTitle').textContent=(id?'Edit ':'New ')+c.title;
 f.innerHTML=c.fields.map(([n,label,type])=>{
  const v=row[n]??'';
  if(type==='textarea')return `<div class="field"><label>${esc(label)}</label><textarea name="${n}">${esc(v)}</textarea></div>`;
  if(type==='check')return `<label class="switch"><input type="checkbox" name="${n}" ${v?'checked':''}> ${esc(label)}</label>`;
  if(type==='select-category')return `<div class="field"><label>${esc(label)}</label><select name="${n}"><option value="Hero" ${v==='Hero'?'selected':''}>Hero (homepage background)</option><option value="Gallery" ${v==='Gallery'||!v?'selected':''}>Gallery (general photo gallery)</option></select></div>`;
  const inputType=type==='number'?'number':n==='date'?'date':'text';
  return `<div class="field"><label>${esc(label)}</label><input name="${n}" type="${inputType}" value="${esc(v)}"></div>`;
 }).join('')+'<button class="btn gold" type="submit">Save Changes</button>';
 m.classList.add('open');
 f.onsubmit=async e=>{
  e.preventDefault();const data={};
  c.fields.forEach(([n])=>{const x=f.elements[n];if(x)data[n]=x.type==='checkbox'?x.checked:(x.type==='number'?Number(x.value)||0:x.value)});
  try{await api(c.resource,id?'PATCH':'POST',id?{id,data}:{data});m.classList.remove('open');toast(id?'Changes saved':'Created successfully');page==='gallery'?await loadGallery():await loadContent(page)}catch(err){toast(err.message,'error')}
 };
}
async function loadHero(){
 try{
  const d=await api('settings'),s=(d.items||[])[0]||{};
  ['hero_eyebrow','hero_title','hero_body','hero_interval_seconds'].forEach(n=>{const x=$('#heroForm').elements[n];if(x)x.value=s[n]??''});
  ['about_label','about_heading','about_body','about_quote','about_image_url'].forEach(n=>{const x=$('#aboutForm').elements[n];if(x)x.value=s[n]??''});
 }catch(e){toast(e.message,'error')}
}
async function saveSettings(form){
 const data={};[...form.elements].forEach(x=>{if(x.name)data[x.name]=x.type==='checkbox'?x.checked:x.value});
 try{await api('settings','POST',{data});toast('Saved successfully')}catch(e){toast(e.message,'error')}
}
async function loadLive(){
 try{
  const d=await api('live_status'),s=(d.items||[])[0]||{},f=$('#liveForm');
  ['title','description','stream_url','embed_url'].forEach(n=>{if(f.elements[n])f.elements[n].value=s[n]??''});
  f.elements.is_live.checked=!!s.is_live;$('#liveStatus').textContent=s.is_live?'LIVE NOW':'OFFLINE';$('#liveBadge').classList.toggle('live',!!s.is_live);
 }catch(e){$('#liveStatus').textContent='ERROR';toast(e.message,'error')}
}
let galleryFilter='all';
async function loadGallery(){
 const el=$('#galleryGrid');el.innerHTML='<div class="loading">Loading media…</div>';
 try{
  const d=await api('gallery'),rows=d.items||[];window.__galleryRows=rows;
  const filtered=galleryFilter==='all'?rows:rows.filter(r=>String(r.category||'').toLowerCase()===galleryFilter);
  if(!rows.length){el.innerHTML='<div class="empty">No photos yet. Upload your first image.</div>';return}
  if(!filtered.length){el.innerHTML='<div class="empty">No photos in this view yet.</div>';return}
  el.innerHTML=filtered.map(r=>`<article class="media"><img src="${esc(r.url)}" alt="${esc(r.caption||'')}"><div class="media-body"><div class="media-title">${esc(r.caption||'Untitled')}</div><div class="media-meta">${esc(r.category||'Gallery')} · order ${esc(r.display_order??0)}${r.is_active===false?' · <span style="color:#60A5FA">hidden</span>':''}</div><button class="btn" data-gedit="${esc(r.id)}">Edit</button> <button class="btn danger" data-gdel="${esc(r.id)}">Delete</button></div></article>`).join('');
  $$('[data-gedit]').forEach(b=>b.onclick=()=>openEditor('gallery',b.dataset.gedit,rows.find(r=>r.id===b.dataset.gedit)));
  $$('[data-gdel]').forEach(b=>b.onclick=async()=>{if(!confirm('Delete this media record?'))return;try{await api('gallery','DELETE',{id:b.dataset.gdel});toast('Photo removed');await loadGallery()}catch(e){toast(e.message,'error')}});
 }catch(e){el.innerHTML=`<div class="errorbox">${esc(e.message)}</div>`}
}
function setGalleryFilter(f){galleryFilter=f;$$('#galleryFilters [data-gfilter]').forEach(b=>b.classList.toggle('active',b.dataset.gfilter===f));loadGallery()}
async function upload(file){
 if(!file)return;if(file.size>5*1024*1024){toast('Image must be 5MB or smaller.','error');return}
 const category=$('#uploadCategory')?.value||'Gallery';
 const reader=new FileReader();
 reader.onload=async()=>{
  try{
   const token=await TCCAdmin.token(),parts=String(reader.result).split(',');
   const r=await fetch('/api/upload',{method:'POST',headers:{Authorization:`Bearer ${token}`,'Content-Type':'application/json'},body:JSON.stringify({contentType:file.type,dataBase64:parts[1],caption:file.name.replace(/\.[a-z0-9]+$/i,''),category})});
   let d={};try{d=await r.json()}catch(_){}
   if(!r.ok)throw Error(d.error||`Upload failed (${r.status})`);
   toast('Photo uploaded successfully');await loadGallery();
  }catch(e){toast(e.message,'error')}
 };reader.readAsDataURL(file);
}
async function privatePage(p){
 const el=$(`#table-${p}`);el.innerHTML='<div class="loading">Loading…</div>';
 try{
  const d=await api(resourceMap[p]),rows=d.items||[];
  if(!rows.length){el.innerHTML='<div class="empty">No records yet.</div>';return}
  const keys=Object.keys(rows[0]).slice(0,7);
  el.innerHTML=`<div class="table-wrap"><table><thead><tr>${keys.map(k=>`<th>${esc(k.replaceAll('_',' '))}</th>`).join('')}</tr></thead><tbody>${rows.map(r=>'<tr>'+keys.map(k=>`<td>${esc(r[k])}</td>`).join('')+'</tr>').join('')}</tbody></table></div>`;
 }catch(e){el.innerHTML=`<div class="errorbox">${esc(e.message)}</div>`}
}
async function dashboard(){
 for(const [id,r] of [['cnews','news'],['cevents','events'],['cprayers','prayer_requests'],['cmessages','visitors']]){
  try{$('#'+id).textContent=(await api(r)).items?.length??0}catch(_){$('#'+id).textContent='—'}
 }
}
async function analytics(){
 for(const [id,r] of [['cvisitors','visitors'],['csubs','subscribers'],['cgiving','giving_records'],['cgallery','gallery']]){
  try{$('#'+id).textContent=(await api(r)).items?.length??0}catch(_){$('#'+id).textContent='—'}
 }
}
async function loadSettings(){
 try{
  const d=await api('settings'),s=(d.items||[])[0]||{};
  ['church_name','email','phone','location','map_url','logo_url'].forEach(n=>{const x=$('#settingsForm').elements[n];if(x)x.value=s[n]??''});
  ['facebook_url','instagram_url','youtube_url','spotify_url'].forEach(n=>{const x=$('#socialForm').elements[n];if(x)x.value=s[n]??''});
 }catch(e){toast(e.message,'error')}
}
function load(p){
 if(configs[p])loadContent(p);else if(p==='dashboard')dashboard();else if(p==='analytics')analytics();else if(p==='hero')loadHero();else if(p==='live')loadLive();else if(p==='gallery')loadGallery();else if(['prayers','messages','subscribers','giving'].includes(p))privatePage(p);else if(p==='settings')loadSettings();else if(p==='admins')$('#adminInfo').textContent=TCCAdmin.user?`Signed in as ${TCCAdmin.user.email}`:'Not signed in';else if(p==='community'){loadCommunity();loadStructure();}else if(p==='applications')loadApplications();else if(p==='moderation')loadModeration();else if(p==='identity-audit')loadIdentityAudit();
}

// --- Community Management -------------------------------------------------
async function loadStructure(){
 try{
  const r=await fetch('../api/community?action=manage-structure',{headers:{Authorization:'Bearer '+await TCCAdmin.token()}});
  const d=await r.json();if(!r.ok)throw Error(d.error||'Could not load structure');
  const rows=d.items||[],admin=d.role?.role==='admin';
  $('#communityStructure').innerHTML=rows.length?'<table><thead><tr><th>Department</th><th>Group Chat</th><th>Head</th><th>Actions</th></tr></thead><tbody>'+rows.map(x=>{
   const h=x.head?.member_profiles?.full_name||'Not assigned',g=x.group?.name||'Not created';
   return `<tr><td>${esc(x.name)}</td><td>${esc(g)}</td><td>${esc(h)}</td><td><button class="btn" data-group-edit="${esc(x.id)}" data-group-name="${esc(x.group?.name||'Department Group Chat')}">Rename Group</button> ${admin?`<button class="btn" data-head="${esc(x.id)}">Assign Head</button> <button class="btn" data-remove-head="${esc(x.id)}">Remove Head</button>`:''}</td></tr>`;
  }).join('')+'</tbody></table>':'<div class="notice">No active departments found.</div>';
  $$('#communityStructure [data-group-edit]').forEach(b=>b.onclick=async()=>{
   const name=prompt('Department group name:',b.dataset.groupName);if(name===null)return;
   try{const r=await fetch('../api/community?action=manage-structure',{method:'POST',headers:{Authorization:'Bearer '+await TCCAdmin.token(),'Content-Type':'application/json'},body:JSON.stringify({action:'group-name',department_id:b.dataset.groupEdit,name})});const d=await r.json();if(!r.ok)throw Error(d.error);loadStructure()}catch(e){toast(e.message,'error')}
  });
  $$('#communityStructure [data-head]').forEach(b=>b.onclick=async()=>{
   const email=prompt('Email of approved member to make Department Head:');if(!email)return;
   try{const r=await fetch('../api/community?action=manage-structure',{method:'POST',headers:{Authorization:'Bearer '+await TCCAdmin.token(),'Content-Type':'application/json'},body:JSON.stringify({action:'assign-head',department_id:b.dataset.head,email})});const d=await r.json();if(!r.ok)throw Error(d.error);loadStructure()}catch(e){toast(e.message,'error')}
  });
  $$('#communityStructure [data-remove-head]').forEach(b=>b.onclick=async()=>{
   if(!confirm('Remove this department head?'))return;
   try{const r=await fetch('../api/community?action=manage-structure',{method:'POST',headers:{Authorization:'Bearer '+await TCCAdmin.token(),'Content-Type':'application/json'},body:JSON.stringify({action:'remove-head',department_id:b.dataset.removeHead})});const d=await r.json();if(!r.ok)throw Error(d.error);loadStructure()}catch(e){toast(e.message,'error')}
  });
 }catch(e){$('#communityStructure').innerHTML=`<div class="notice">${esc(e.message)}</div>`}
}
async function loadCommunity(){
 try{
  const d=await fetch('../api/content?type=departments').then(r=>r.json()),ds=d.items||d||[];
  const sel=$('#communityDept');if(sel)sel.innerHTML=ds.map(x=>`<option value="${esc(x.id)}">${esc(x.name)}</option>`).join('');
  const r=await fetch('../api/community?action=manage-members',{headers:{Authorization:'Bearer '+await TCCAdmin.token()}});
  const data=await r.json();if(!r.ok)throw Error(data.error||'Could not load community members');
  const rows=data.items||[],pending=rows.filter(x=>x.status==='pending'),active=rows.filter(x=>x.status!=='pending');
  $('#communityPending').innerHTML=pending.length?'<table><thead><tr><th>Name</th><th>Email</th><th>Department</th><th>Granted</th><th>Action</th></tr></thead><tbody>'+pending.map(x=>{
   const p=x.member_profiles||{};
   return `<tr><td>${esc(p.full_name||'—')}</td><td>${esc(p.email||'—')}</td><td>${esc(x.departments?.name||'—')}</td><td>${esc(x.granted_at?new Date(x.granted_at).toLocaleString():'—')}</td><td><button class="btn gold" data-community-approve="${esc(x.user_id)}">Verify &amp; Approve</button></td></tr>`;
  }).join('')+'</tbody></table>':'<div class="notice">No members are waiting for verification.</div>';
  $('#communityTable').innerHTML=active.length?'<table><thead><tr><th>Name</th><th>Email</th><th>Department</th><th>Status</th><th>Verified</th><th>Action</th></tr></thead><tbody>'+active.map(x=>{
   const p=x.member_profiles||{};
   return `<tr><td>${esc(p.full_name||'—')}</td><td>${esc(p.email||'—')}</td><td>${esc(x.departments?.name||'—')}</td><td>${esc(x.status)}</td><td>${esc(x.verified_at?new Date(x.verified_at).toLocaleDateString():'—')}</td><td><button class="btn" data-community-status="${esc(x.user_id)}" data-next="${x.status==='active'?'suspended':'active'}">${x.status==='active'?'Suspend':'Activate'}</button></td></tr>`;
  }).join('')+'</tbody></table>':'<div class="notice">No verified community members yet.</div>';
  $$('#communityPending [data-community-approve]').forEach(b=>b.onclick=async()=>{
   const note=prompt('Verification note (optional):','Identity/details verified by church administrator');if(note===null)return;
   try{const r=await fetch('../api/community?action=manage-members',{method:'POST',headers:{Authorization:'Bearer '+await TCCAdmin.token(),'Content-Type':'application/json'},body:JSON.stringify({action:'approve',user_id:b.dataset.communityApprove,verification_note:note})});const x=await r.json();if(!r.ok)throw Error(x.error);loadCommunity()}catch(e){toast(e.message,'error')}
  });
  $$('#communityTable [data-community-status]').forEach(b=>b.onclick=async()=>{
   try{const r=await fetch('../api/community?action=manage-members',{method:'POST',headers:{Authorization:'Bearer '+await TCCAdmin.token(),'Content-Type':'application/json'},body:JSON.stringify({action:'status',user_id:b.dataset.communityStatus,status:b.dataset.next})});const x=await r.json();if(!r.ok)throw Error(x.error);loadCommunity()}catch(e){toast(e.message,'error')}
  });
 }catch(e){$('#communityPending').innerHTML=`<div class="notice">${esc(e.message)}</div>`;$('#communityTable').innerHTML=''}
}
async function loadApplications(){
 try{
  const r=await fetch('../api/community-application',{headers:{Authorization:'Bearer '+await TCCAdmin.token()}});
  const d=await r.json();if(!r.ok)throw Error(d.error||'Could not load applications');
  const rows=d.items||[];
  $('#applicationsTable').innerHTML=rows.length?'<table><thead><tr><th>Applicant</th><th>Email</th><th>Department</th><th>Submitted</th><th>Status</th><th>Action</th></tr></thead><tbody>'+rows.map(x=>`<tr><td>${esc(x.full_name)}</td><td>${esc(x.email)}</td><td>${esc(x.departments?.name||'—')}</td><td>${esc(x.created_at?new Date(x.created_at).toLocaleString():'—')}</td><td>${esc(x.status)}</td><td>${x.status==='pending'?`<button class="btn gold" data-app-approve="${esc(x.id)}">Review &amp; Approve</button> <button class="btn" data-app-reject="${esc(x.id)}">Reject</button>`:`<button class="btn" data-app-view="${esc(x.id)}">View</button>`}</td></tr>`).join('')+'</tbody></table>':'<div class="notice">No applications found.</div>';
  $$('[data-app-approve]').forEach(b=>b.onclick=async()=>{const note=prompt('Approval note (optional):','Applicant reviewed by church administrator');if(note===null)return;await applicationAction(b.dataset.appApprove,'approve',note)});
  $$('[data-app-reject]').forEach(b=>b.onclick=async()=>{const note=prompt('Reason/note for rejection:');if(note===null)return;await applicationAction(b.dataset.appReject,'reject',note)});
  $$('[data-app-view]').forEach(b=>b.onclick=()=>{const x=rows.find(a=>a.id===b.dataset.appView);if(x)alert(`Name: ${x.full_name}\nEmail: ${x.email}\nPhone: ${x.phone||'—'}\nDepartment: ${x.departments?.name||'—'}\nBio: ${x.bio||'—'}\nReason: ${x.reason||'—'}\nStatus: ${x.status}`)});
 }catch(e){$('#applicationsTable').innerHTML=`<div class="notice">${esc(e.message)}</div>`}
}
async function applicationAction(id,action,note){
 try{const r=await fetch('../api/community-application',{method:'PATCH',headers:{Authorization:'Bearer '+await TCCAdmin.token(),'Content-Type':'application/json'},body:JSON.stringify({id,action,note})});const d=await r.json();if(!r.ok)throw Error(d.error||'Action failed');loadApplications();if(action==='approve')loadCommunity();}catch(e){toast(e.message,'error')}
}
async function loadModeration(){
 try{
  const r=await fetch('../api/community?action=moderation-reports',{headers:{Authorization:'Bearer '+await TCCAdmin.token()}});
  const d=await r.json();if(!r.ok)throw Error(d.error||'Could not load reports');
  const rows=d.items||[];
  $('#moderationTable').innerHTML=rows.length?'<table><thead><tr><th>Time</th><th>Reason</th><th>Reporter</th><th>Reported</th><th>Status</th><th>Action</th></tr></thead><tbody>'+rows.map(x=>`<tr><td>${esc(new Date(x.created_at).toLocaleString())}</td><td>${esc(x.reason)}</td><td><code>${esc(x.reporter_id)}</code></td><td><code>${esc(x.reported_id||'—')}</code></td><td>${esc(x.status)}</td><td>${x.status!=='closed'?`<button class="btn" data-mod-review="${esc(x.id)}">Mark Reviewed</button> <button class="btn gold" data-mod-close="${esc(x.id)}">Close</button>`:'—'}</td></tr>`).join('')+'</tbody></table>':'<div class="notice">No reports filed.</div>';
  $$('[data-mod-review]').forEach(b=>b.onclick=()=>moderationAction(b.dataset.modReview,'reviewed'));
  $$('[data-mod-close]').forEach(b=>b.onclick=()=>moderationAction(b.dataset.modClose,'closed'));
 }catch(e){$('#moderationTable').innerHTML=`<div class="notice">${esc(e.message)}</div>`}
}
async function moderationAction(id,status){
 try{const r=await fetch('../api/community?action=moderation-reports',{method:'PATCH',headers:{Authorization:'Bearer '+await TCCAdmin.token(),'Content-Type':'application/json'},body:JSON.stringify({id,status})});const d=await r.json();if(!r.ok)throw Error(d.error);loadModeration()}catch(e){toast(e.message,'error')}
}
async function loadIdentityAudit(){
 try{
  const r=await fetch('../api/community?action=identity-audit',{headers:{Authorization:'Bearer '+await TCCAdmin.token()}});
  const d=await r.json();if(!r.ok)throw Error(d.error||'Could not load identity audit');
  const rows=d.items||[];
  $('#identityAuditTable').innerHTML=rows.length?'<table><thead><tr><th>Time</th><th>Action</th><th>Member</th><th>Department</th><th>Actor</th><th>Note</th></tr></thead><tbody>'+rows.map(x=>`<tr><td>${esc(new Date(x.created_at).toLocaleString())}</td><td>${esc(x.action)}</td><td><code>${esc(x.user_id||'—')}</code></td><td>${esc(x.departments?.name||'—')}</td><td><code>${esc(x.actor_id||'—')}</code></td><td>${esc(x.note||'—')}</td></tr>`).join('')+'</tbody></table>':'<div class="notice">No identity events recorded yet.</div>';
 }catch(e){$('#identityAuditTable').innerHTML=`<div class="notice">${esc(e.message)}</div>`}
}

function bind(){
 $$('[data-p]').forEach(b=>b.onclick=()=>go(b.dataset.p));
 $$('[data-go]').forEach(b=>b.onclick=()=>go(b.dataset.go));
 $$('#galleryFilters [data-gfilter]').forEach(b=>b.onclick=()=>setGalleryFilter(b.dataset.gfilter));
 $$('[data-create]').forEach(b=>b.onclick=()=>openEditor(b.dataset.create,null,{}));
 $$('[data-search]').forEach(i=>i.oninput=()=>table(cache[i.dataset.search]||[],i.dataset.search,i.value));
 $('#closeModal')?.addEventListener('click',()=>$('#modal').classList.remove('open'));
 $('#modal')?.addEventListener('click',e=>{if(e.target.id==='modal')$('#modal').classList.remove('open')});
 $('#viewSite')?.addEventListener('click',()=>location.href='/');
 $('#logout')?.addEventListener('click',async()=>{await TCCAdmin.logout();location.reload()});
 $('#menu')?.addEventListener('click',()=>{$('#side').classList.add('open');$('#scrim').classList.add('open')});
 $('#scrim')?.addEventListener('click',()=>{$('#side').classList.remove('open');$('#scrim').classList.remove('open')});
 $('#heroForm')?.addEventListener('submit',e=>{e.preventDefault();saveSettings(e.target)});
 $('#aboutForm')?.addEventListener('submit',e=>{e.preventDefault();saveSettings(e.target)});
 $('#settingsForm')?.addEventListener('submit',e=>{e.preventDefault();saveSettings(e.target)});
 $('#socialForm')?.addEventListener('submit',e=>{e.preventDefault();saveSettings(e.target)});
 $('#liveForm')?.addEventListener('submit',async e=>{e.preventDefault();const data={};[...e.currentTarget.elements].forEach(x=>{if(x.name)data[x.name]=x.type==='checkbox'?x.checked:x.value});try{await api('live_status','POST',{data});toast('Live settings saved');await loadLive()}catch(x){toast(x.message,'error')}});
 $('#uploadBtn')?.addEventListener('click',()=>$('#fileInput').click());
 $('#fileInput')?.addEventListener('change',e=>{if(e.target.files[0])upload(e.target.files[0]);e.target.value=''});
 $('#refreshCommunity')?.addEventListener('click',loadCommunity);
 $('#refreshApplications')?.addEventListener('click',loadApplications);
 $('#refreshModeration')?.addEventListener('click',loadModeration);
 $('#refreshIdentityAudit')?.addEventListener('click',loadIdentityAudit);
 $('#refreshStructure')?.addEventListener('click',loadStructure);
 $('#communityGrant')?.addEventListener('submit',async e=>{
  e.preventDefault();const f=e.target,m=$('#communityMsg');m.textContent='Working…';
  try{
   const r=await fetch('../api/community?action=manage-members',{method:'POST',headers:{Authorization:'Bearer '+await TCCAdmin.token(),'Content-Type':'application/json'},body:JSON.stringify({action:'grant',...Object.fromEntries(new FormData(f))})});
   const d=await r.json();if(!r.ok)throw Error(d.error);
   m.textContent='Member provisioned and placed in the verification queue. They cannot enter Community until approved.';f.reset();loadCommunity();
  }catch(x){m.textContent=x.message}
 });
}
async function boot(){
 try{
  const u=await TCCAdmin.init();if(!u){showLogin();return}
  $('#app').classList.remove('hidden');bind();go(location.hash.slice(1)||'dashboard');
 }catch(e){console.error(e);showLogin(e.message)}
}
boot();
})();