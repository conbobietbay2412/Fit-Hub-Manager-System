const fs = require('fs');
const path = require('path');
const out = __dirname;
const sql = fs.readFileSync(path.join(out, '../../sql/01_create_schema.sql'), 'utf8').replace(/--[^\n]*/g, '');
const tables = [];
const refs = [];
function split(s) {
  let depth = 0, quoted = false, start = 0, parts = [];
  for (let i=0;i<s.length;i++) {
    if(s[i]==="'") { if(quoted && s[i+1]==="'") {i++;continue;} quoted=!quoted; }
    if(quoted) continue;
    if(s[i]==='(') depth++;
    if(s[i]===')') depth--;
    if(s[i]===',' && depth===0) {parts.push(s.slice(start,i).trim());start=i+1;}
  }
  parts.push(s.slice(start).trim()); return parts;
}
for(const m of sql.matchAll(/CREATE TABLE\s+(\w+)\s*\(([\s\S]*?)\);/g)) {
  const t={name:m[1],cols:[],pk:[],unique:[]};
  for(const p of split(m[2])) {
    if(/^(CONSTRAINT|PRIMARY|FOREIGN|UNIQUE|CHECK)\b/i.test(p)) {
      const pk=p.match(/PRIMARY KEY\s*\(([^)]+)\)/i); if(pk)t.pk.push(...split(pk[1]));
      const uq=p.match(/UNIQUE\s*\(([^)]+)\)/i); if(uq)t.unique.push(split(uq[1]));
      const fk=p.match(/FOREIGN KEY\s*\(([^)]+)\)\s*REFERENCES\s+(\w+)\s*\(([^)]+)\)/i);
      if(fk)refs.push({child:t.name,cols:split(fk[1]),parent:fk[2],targets:split(fk[3])});
      continue;
    }
    const c=p.match(/^(\w+)\s+([A-Z]+(?:\s*\([^)]*\))?)/i);
    if(!c)throw Error('Cannot parse '+p);
    t.cols.push({name:c[1],type:c[2].replace(/\s+/g,''),required:/NOT NULL|PRIMARY KEY/i.test(p)});
    if(/PRIMARY KEY/i.test(p))t.pk.push(c[1]);
    if(/UNIQUE/i.test(p))t.unique.push([c[1]]);
    const fk=p.match(/REFERENCES\s+(\w+)\s*\(([^)]+)\)/i);
    if(fk)refs.push({child:t.name,cols:[c[1]],parent:fk[1],targets:split(fk[2])});
  }
  for(const c of t.cols)if(t.pk.includes(c.name))c.required=true;
  tables.push(t);
}
const byName=Object.fromEntries(tables.map(t=>[t.name,t]));
for(const r of refs) {
  const t=byName[r.child];
  r.optional=r.cols.some(n=>!t.cols.find(c=>c.name===n).required);
  r.one=[t.pk,...t.unique].some(k=>k.length===r.cols.length&&k.every(n=>r.cols.includes(n)));
  if(!byName[r.parent]||r.targets.some(n=>!byName[r.parent].cols.some(c=>c.name===n)))throw Error('Invalid reference');
}
const groups={
  '00-toan-bo':tables.map(t=>t.name),
  '01-hoi-vien-khuyen-mai':['HangHoiVien','HoiVien','LichSuHang','KhuyenMai','KhuyenMaiHoiVien','KhuyenMaiChiNhanh','ChiNhanh','CheckIn','NhanVien'],
  '02-nhan-su-chi-nhanh':['ChiNhanh','VaiTro','NhanVien','PhongTap','PhanCong','BangHoaHong'],
  '03-ban-hang-thanh-toan':['DanhMuc','SanPhamDichVu','SanPham','ThoiHanDichVu','HoiVien','ChiNhanh','NhanVien','KhuyenMai','HoaDon','ChiTietHoaDon','ThanhToan','LoHang','GoiDaMua'],
  '04-kho-hang':['ChiNhanh','NhanVien','SanPhamDichVu','SanPham','PhieuNhap','LoHang','TonKhoTheoLo','PhieuDieuChuyen','ChiTietDieuChuyen','LoDangBan'],
  '05-lop-hoc-pt':['ThoiHanDichVu','ChiTietDichVu','PhongTap','NhanVien','HoiVien','ChiNhanh','GoiDaMua','LopHoc','LichLop','XepLichBuoiHoc','LichHen','ChiTietLopHoc','CheckIn','ChiTietSuDungDichVu','DanhGiaHLV']
};
const titles=['Toàn bộ hệ thống','Hội viên & khuyến mãi','Nhân sự & chi nhánh','Bán hàng & thanh toán','Kho hàng','Lớp học & PT'];
const esc=s=>s.replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;');
function mermaid(names) {
  // HTML labels allow a single compact column and independent PK/FK typography.
  let s='%%{init: {"theme":"base","securityLevel":"loose","flowchart":{"htmlLabels":true,"nodeSpacing":20,"rankSpacing":45,"padding":0,"curve":"stepBefore","useMaxWidth":false},"themeVariables":{"fontFamily":"Arial","fontSize":"15px","lineColor":"#70869a"}}}%%\nflowchart LR\n';
  for(const n of names) { const t=byName[n];
    let label=`<table style='border-collapse:collapse;text-align:left;font-size:15px;line-height:21px'><tr><th style='background:#174c70;color:white;padding:5px 9px'>${n}</th></tr>`;
    for(const c of t.cols) {let name=c.name;if(t.pk.includes(c.name))name=`<b>${name}</b>`;if(refs.some(r=>r.child===n&&r.cols.includes(c.name)))name=`<i>${name}</i>`;label+=`<tr><td style='padding:0 9px'>${name}</td></tr>`;}
    label+='</table>';
    s+=`    ${n}["${label}"]\n`;
  }
  const pairs=new Map();
  for(const r of refs.filter(r=>names.includes(r.child)&&names.includes(r.parent))){const key=r.parent+'-'+r.child;if(!pairs.has(key))pairs.set(key,[]);pairs.get(key).push(r);}
  for(const links of pairs.values()){const r=links[0];const label=links.length===1?`${r.optional?'0..1':'1'} : ${r.one?'0..1':'0..N'}`:`${links.length} FK`;s+=`    ${r.parent} ---|"${label}"| ${r.child}\n`;}
  s+='    classDef default fill:#ffffff,stroke:#9aafc1,stroke-width:1px;\n';
  return s;
}
function svg(names,title) {
  const rr=refs.filter(r=>names.includes(r.child)&&names.includes(r.parent));
  const levels={};function level(n){if(levels[n]!==undefined)return levels[n];const parents=rr.filter(r=>r.child===n);return levels[n]=parents.length?1+Math.max(...parents.map(r=>level(r.parent))):0;}
  names.forEach(level);
  const pos={},heights={},ys={};
  for(const n of names){const l=levels[n];ys[l]??=110;pos[n]={x:40+l*570,y:ys[l]};heights[n]=46+byName[n].cols.length*24;ys[l]+=heights[n]+90;}
  const w= Math.max(...Object.values(pos).map(p=>p.x))+480,h=Math.max(...Object.values(ys))+30;
  let s=`<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}"><style>text{font-family:Consolas,monospace;font-size:13px}.head{font-weight:bold;fill:white;font-size:17px}.edge{fill:none;stroke:#7891aa;stroke-width:1.4}.label{font-size:12px;fill:#354b60;paint-order:stroke;stroke:white;stroke-width:4px;stroke-linejoin:round}</style><rect width="100%" height="100%" fill="#f4f7fb"/><text x="40" y="35" style="font-size:24px;font-weight:bold">FITLIFE HUB — ${esc(title)}</text><text x="40" y="65">PK: khóa chính · FK: khóa ngoại · UK: duy nhất · ?: cho phép NULL · Đường nối: khóa ngoại</text><text x="40" y="87">Mỗi bảng con → 1 hoặc 0..1 bảng cha; mỗi bảng cha → 0..N hoặc 0..1 bảng con. Di chuột vào đường nối để xem cột.</text>`;
  rr.forEach((r,i)=>{const a=pos[r.parent],b=pos[r.child],child=byName[r.child],parent=byName[r.parent];const ay=a.y+44+parent.cols.findIndex(c=>c.name===r.targets[0])*24,by=b.y+44+child.cols.findIndex(c=>c.name===r.cols[0])*24;const x=a.x+440,m=x+35+(i%9)*8;s+=`<g><title>${r.child}(${r.cols}) → ${r.parent}(${r.targets})</title><path class="edge" d="M${x},${ay} H${m} V${by} H${b.x}"/><text class="label" x="${x+5}" y="${ay-5}">${r.optional?'0..1':'1'}</text><text class="label" x="${b.x-35}" y="${by-5}">${r.one?'0..1':'0..N'}</text></g>`;});
  for(const n of names){const t=byName[n],p=pos[n];s+=`<g><rect x="${p.x}" y="${p.y}" width="440" height="${heights[n]}" rx="7" fill="white" stroke="#b5c6d7"/><path d="M${p.x+7},${p.y} H${p.x+433} Q${p.x+440},${p.y} ${p.x+440},${p.y+7} V${p.y+34} H${p.x} V${p.y+7} Q${p.x},${p.y} ${p.x+7},${p.y}" fill="#174c70"/><text class="head" x="${p.x+12}" y="${p.y+24}">${n}</text>`;
    t.cols.forEach((c,i)=>{let keys=[];if(t.pk.includes(c.name))keys.push('PK');if(refs.some(r=>r.child===n&&r.cols.includes(c.name)))keys.push('FK');if(t.unique.some(k=>k.length===1&&k[0]===c.name))keys.push('UK');const y=p.y+49+i*24;s+=`<text x="${p.x+10}" y="${y}" fill="${keys.includes('PK')?'#9a5700':'#24384b'}">${esc(c.name)}${c.required?'':' ?'}</text><text x="${p.x+225}" y="${y}" fill="#64748b">${esc(c.type)}</text><text x="${p.x+375}" y="${y}" fill="#174c70">${keys.join(',')}</text>`;});s+='</g>';
  }return s+'</svg>';
}
let dbml='// Generated from sql/01_create_schema.sql. CHECK/default expressions omitted.\n';
for(const t of tables){dbml+=`Table ${t.name} {\n`;for(const c of t.cols){let flags=[];if(t.pk.length===1&&t.pk.includes(c.name))flags.push('pk');if(c.required)flags.push('not null');if(t.unique.some(k=>k.length===1&&k[0]===c.name))flags.push('unique');dbml+=`  ${c.name} ${c.type}${flags.length?' ['+flags.join(', ')+']':''}\n`;}const indices=[...(t.pk.length>1?[{k:t.pk,flag:'pk'}]:[]),...t.unique.filter(k=>k.length>1).map(k=>({k,flag:'unique'}))];if(indices.length)dbml+='  indexes {\n'+indices.map(i=>`    (${i.k.join(', ')}) [${i.flag}]`).join('\n')+'\n  }\n';dbml+='}\n\n';}
for(const r of refs)dbml+=`Ref: ${r.child}.${r.cols.length>1?'('+r.cols.join(', ')+')':r.cols[0]} ${r.one?'-':'>'} ${r.parent}.${r.targets.length>1?'('+r.targets.join(', ')+')':r.targets[0]}\n`;
fs.writeFileSync(path.join(out,'fitlife.dbml'),dbml);
let i=0;
for(const [key,names] of Object.entries(groups)){fs.writeFileSync(path.join(out,key+'.mmd'),mermaid(names));i++;}
const options=Object.keys(groups).map((key,i)=>`<option value="${key}">${titles[i]}</option>`).join('');
const diagrams=Object.fromEntries(Object.entries(groups).map(([key,names])=>[key,mermaid(names)]));
const template=fs.readFileSync(path.join(out,'viewer-template.html'),'utf8');
fs.writeFileSync(path.join(out,'index.html'),template.replace('__OPTIONS__',options).replace('__DIAGRAMS__',JSON.stringify(diagrams)));
fs.writeFileSync(path.join(out,'README.md'),'# Mermaid ERD FitLife Hub\n\nM? index.html ?? xem 6 s? ??, thu ph?ng v? xu?t SVG t? Mermaid. Th? vi?n mermaid.min.js ???c l?u c?c b?.\n\nKh?a ch?nh in ??m; kh?a ngo?i in nghi?ng; PK + FK in ??m nghi?ng. Kh?ng hi?n th? ki?u d? li?u. Nh?n ???ng n?i: s? b?n ghi cha : s? b?n ghi con. D?ng Mermaid flowchart v?i nh?n b?ng HTML ?? c? ??nh d?ng t?ng thu?c t?nh.\n\nNgu?n: sql/01_create_schema.sql, 35 b?ng v? 68 kh?a ngo?i. C?c file .mmd l? ngu?n Mermaid, kh?ng c?n database. CHECK, DEFAULT v? UNIQUE kh?ng hi?n th? tr?n s? ??. C?c SVG t?o b?i phi?n b?n tr??c ???c thay b?ng b?n xu?t t? n?t T?i SVG trong giao di?n.\n\nT?o l?i: node docs/erd/generate-erd.cjs\n');
console.log(JSON.stringify({tables:tables.length,foreignKeys:refs.length,compositeForeignKeys:refs.filter(r=>r.cols.length>1),diagrams:Object.keys(groups).length},null,2));
