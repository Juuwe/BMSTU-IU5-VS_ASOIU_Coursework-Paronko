'use strict';
const $ = s => document.querySelector(s);
const $$ = s => [...document.querySelectorAll(s)];
let currentTab='pong', mode=null, state=null, running=false, busy=false, zoom=1, selected=null, timer=null;
const pongInput=new PongInput();
const hex=(n,width=4)=>'0x'+Number(n||0).toString(16).toUpperCase().padStart(width,'0');
const names=['FETCH','FETCH_WAIT?','DECODE','ADD','SUB','AND','OR','XOR','NOT','CMP','ADDI','SUBI','ANDI','ORI','XORI','CMPI','LOAD_ADDR','LOAD_WB','STORE_ADDR','STORE_WR','JUMP','BEQ','BNE','TAKEN','NEXT','NOP','HALT'];
const fsm={0:'FETCH',1:'DECODE',2:'ADD',3:'SUB',4:'AND',5:'OR',6:'XOR',7:'NOT',8:'CMP',9:'ADDI',10:'SUBI',11:'ANDI',12:'ORI',13:'XORI',14:'CMPI',15:'LOAD_ADDR',16:'LOAD_WB',17:'STORE_ADDR',18:'STORE_WR',19:'JUMP',20:'BEQ',21:'BNE',22:'TAKEN',23:'NEXT',24:'NOP',25:'HALT',26:'FETCH_WAIT',27:'LOAD_WAIT',28:'COLLISION'};
const desc={pc:['Program Counter','Хранит адрес следующей команды. PC увеличивается при выборке или загружается при переходе.'],rom:['Instruction ROM','Память команд 1024 × 32; синхронное чтение команды по адресу PC.'],ir:['Регистр команды','Хранит текущую 32-битную команду и её поля opcode, регистров и immediate.'],mra2:['MUX адреса чтения','Выбирает второй адрес чтения регистрового файла.'],mb:['MUX операнда ALU','Выбирает регистр или immediate для второго операнда ALU.'],mwb:['MUX записи','Выбирает результат ALU или данные памяти для записи в регистр.'],mrd:['MUX чтения памяти','Выбирает данные RAM, видеопамяти, MMIO или ноль.'],rf:['Регистровый файл','Восемь регистров по 16 бит, два порта чтения и один порт записи. R0 всегда равен нулю.'],alu:['Арифметико-логическое устройство','Выполняет арифметические, логические операции и проверку столкновения.'],flg:['Флаги','Флаги Z и C сохраняют результат последней операции, которая их обновляет.'],ar:['Регистр адреса','Фиксирует адрес данных для операции загрузки или записи.'],nsl:['Логика next_state','Вычисляет следующее состояние автомата управления.'],sq:['Регистр состояния','Хранит состояние автомата Мура.'],ol:['Логика выходов','Формирует управляющие сигналы для текущего состояния.'],dec:['Декодер адреса','Выбирает RAM, видеопамять или MMIO по адресу данных.'],ram:['Data RAM','Синхронная память данных размером 1024 × 16.'],vid:['Video Memory','Восемь строк видеопамяти; младшие восемь бит каждой строки — пиксели матрицы.'],mmio:['MMIO','Интерфейс устройств в диапазоне адресов 0xF000–0xF0FF.'],led:['LED-матрица','Отображает восемь строк видеопамяти.'],dev_pong_btn:['Кнопки Pong','Четыре бита состояния кнопок, адрес 0xF000.'],dev_pong_score:['Счёт Pong','16-битный регистр счёта по адресу 0xF001.'],dev_bcd_btn:['Кнопки BCD','Два бита ввода счётчика, адрес 0xF010.'],dev_bcd_ind:['Индикатор BCD','Регистр индикатора по адресу 0xF011.']};
const wires={
 c26:['10/PC','Адрес команды в ROM.',s=>hex(s.pc,3)],
 c31:['32/I','Значение на выходе ROM.',s=>hex(s.instr_data,8)],
 c58:['rs1','Номер первого исходного регистра из IR.',s=>(s.ir>>>21)&7],
 c59:['rs2','Номер второго исходного регистра из IR.',s=>(s.ir>>>18)&7],
 c60:['rd','Номер регистра назначения из IR.',s=>(s.ir>>>24)&7],
 c89:['rs1_data','Данные первого порта чтения регистров.',s=>hex(s.alu_a)],
 c94:['imm16','Младшие 16 бит непосредственного операнда.',s=>hex(s.ir&65535)],
 c102:['Y','Результат ALU.',s=>hex(s.alu_y)],
 c104:['wb_data','Данные на входе записи регистрового файла.',s=>hex(s.wb_data)],
 c130:['opcode','Код операции из регистра команды.',s=>hex(s.ir>>>27,2)],
 c137:['data_addr','Зафиксированный адрес на шине данных.',s=>hex(s.addr)],
 c152:['RAM: addr / we','Адрес RAM и сигнал записи в память.',s=>`${hex(s.addr&1023,3)} / ${s.data_we&&s.addr<1024?1:0}`],
 c159:['Video: addr / we','Адрес строки видеопамяти и сигнал записи.',s=>`${s.addr&7} / ${s.data_we&&s.addr>=0x1000&&s.addr<=0x1007?1:0}`],
 c163:['MMIO: addr / we','Младший байт адреса и сигнал записи MMIO.',s=>`${hex(s.addr&255,2)} / ${s.data_we&&s.addr>=0xf000&&s.addr<=0xf0ff?1:0}`],
 c178:['mmio_rdata','Ответ подключённой периферии.',s=>hex(s.mmio_rdata)],
 c184:['matrix_rows','Восемь строк видеопамяти.',s=>s.rows.map(x=>hex(x,2)).join(' ')]
};
function notice(text){const el=$('#toast');el.textContent=text;el.classList.add('show');clearTimeout(timer);timer=setTimeout(()=>el.classList.remove('show'),4000)}
async function api(path,body){const r=await fetch(path,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)});const d=await r.json();if(!r.ok)throw Error(d.error||'Ошибка запроса');return d}
function showTab(tab){currentTab=tab;$$('.view').forEach(x=>x.classList.toggle('active',x.id===tab));$$('.nav').forEach(x=>x.classList.toggle('active',x.dataset.tab===tab));$('#crumb').textContent=({pong:'PONG',bcd:'BCD COUNTER',program:'ПРОГРАММЫ',schema:'СХЕМА'})[tab];}
$$('.nav').forEach(x=>x.onclick=()=>showTab(x.dataset.tab));$$('.to-schema').forEach(x=>x.onclick=()=>showTab('schema'));
for(let i=0;i<64;i++){const p=document.createElement('div');p.className='pixel';$('#matrix').append(p);const m=document.createElement('div');m.className='mini-pixel';$('#mini-matrix').append(m)}
function kv(key,value){return `<div class="kv"><span>${key}</span><b>${value}</b></div>`}
function render(){if(!state)return;$('#status').textContent=state.halt?'Процессор остановлен':running?'Симуляция выполняется':'Симуляция на паузе';const visibleScore=mode==='pong'?state.frame_score:state.score;$('#score-left').textContent=String(visibleScore&255).padStart(2,'0');$('#score-right').textContent=String((visibleScore>>8)&255).padStart(2,'0');$('#mini-score').textContent=$('#score-left').textContent+' : '+$('#score-right').textContent;$('#schema-demo').hidden=mode!=='pong';$('#schema-pong').hidden=mode!=='pong';for(const selector of ['.pixel','.mini-pixel'])$$(selector).forEach((p,i)=>p.classList.toggle('on',!!((mode==='pong'?state.frame_rows:state.rows)[Math.floor(i/8)]&(1<<(i%8)))));$('#cpu-stats').innerHTML=kv('Такт',state.cycles)+kv('PC',hex(state.pc,3))+kv('IR',hex(state.ir,8))+kv('FSM',fsm[state.fsm]||state.fsm)+kv('Z / C',`${(state.flags>>1)&1} / ${state.flags&1}`)+kv('Адрес',hex(state.addr))+kv('Запись',state.data_we?'да':'нет');$('#registers').innerHTML=state.regs.map((v,i)=>kv('R'+i,hex(v))).join('');$$('.hotspot').forEach(el=>{let id=el.dataset.id;el.classList.toggle('writing',!!(state.data_we&&((id==='ram'&&state.addr<1024)||(id==='vid'&&state.addr>=0x1000&&state.addr<=0x1007)||(id==='mmio'&&state.addr>=0xf000&&state.addr<=0xf0ff))));});inspect()}
function inspect(){if(selected&&wires[selected]){const w=wires[selected];$('#inspect-title').textContent=w[0];$('#inspect-desc').textContent=w[1];$('#inspect-values').innerHTML=state?kv('Значение',w[2](state)):'';return}if(!selected||!desc[selected])return;$('#inspect-title').textContent=desc[selected][0];$('#inspect-desc').textContent=desc[selected][1];if(!state){$('#inspect-values').innerHTML='';return}let v='';switch(selected){case 'mra2':v=kv('rs2_sel',state.rs2_sel)+kv('ra2',state.ra2);break;case 'mb':v=kv('alu_b_sel',state.alu_b_sel)+kv('B',hex(state.alu_b));break;case 'mwb':v=kv('wb_sel',state.wb_sel)+kv('wb_data',hex(state.wb_data));break;case 'mrd':v=kv('Адрес',hex(state.addr))+kv('data_rdata',hex(state.rdata));break;case 'pc':v=kv('PC',hex(state.pc,3));break;case 'ir':v=kv('IR',hex(state.ir,8))+kv('ir_we',state.ir_we);break;case 'rf':v=kv('reg_we',state.reg_we);break;case 'alu':v=kv('A',hex(state.alu_a))+kv('B',hex(state.alu_b))+kv('Y',hex(state.alu_y));break;case 'flg':v=kv('Z',(state.flags>>1)&1)+kv('C',state.flags&1);break;case 'ar':case 'dec':case 'ram':case 'vid':case 'mmio':v=kv('Адрес',hex(state.addr))+kv('we',state.data_we)+kv('wdata',hex(state.wdata))+kv('rdata',hex(state.rdata));break;case 'sq':case 'nsl':case 'ol':v=kv('Состояние',fsm[state.fsm]||state.fsm);break;case 'dev_pong_score':v=kv('Счёт',hex(state.score));break;case 'dev_bcd_ind':v=kv('Индикатор',hex(state.bcd));break;case 'dev_pong_btn':v=kv('Кнопки',hex(state.pong_buttons,1));break;case 'dev_bcd_btn':v=kv('Кнопки',hex(state.bcd_buttons,1));break;}$('#inspect-values').innerHTML=v}
async function start(which, extra={}){running=false;while(busy)await new Promise(r=>setTimeout(r,10));busy=true;try{state=await api('/api/start',{mode:which,...extra});mode=which;pongInput.reset();render()}catch(e){notice(e.message);throw e}finally{busy=false}}
async function step(cycles=1,pong=pongInput.held,bcd=0,frame=false){if(busy)return null;busy=true;try{state=await api(frame?'/api/frame':'/api/step',{cycles,pong,bcd});if(state.halt)running=false;render();return state}catch(e){running=false;notice(e.message);return null}finally{busy=false}}
async function tick(){if(!running||busy)return;const packet=pongInput.packet();const reads=state?.pong_reads||0;const result=await step(mode==='pong'?900:1000,packet.buttons,0,mode==='pong');if(result)pongInput.acknowledge(packet,reads,result.pong_reads)}
setInterval(tick,70);
$('#start-pong').onclick=async()=>{try{if(mode!=='pong'||!state)await start('pong');running=true;render()}catch(e){}};
$('#reset-pong').onclick=async()=>{try{await start('pong');running=true;render()}catch(e){}};
function pressPong(bit,on){if(on)pongInput.press(bit);else pongInput.release(bit);$$('[data-pong]').forEach(x=>x.classList.toggle('pressed',!!(pongInput.held&Number(x.dataset.pong))))}
$$('[data-pong]').forEach(el=>{let bit=Number(el.dataset.pong);el.addEventListener('pointerdown',e=>{e.preventDefault();el.setPointerCapture(e.pointerId);pressPong(bit,true)});el.addEventListener('pointerup',()=>pressPong(bit,false));el.addEventListener('pointercancel',()=>pressPong(bit,false))});
window.addEventListener('keydown',e=>{
  const bit=pongKey(e);
  if((currentTab==='pong'||currentTab==='schema'&&mode==='pong')&&bit&&!e.repeat){e.preventDefault();pressPong(bit,true)}
});
window.addEventListener('keyup',e=>{const bit=pongKey(e);if(bit)pressPong(bit,false)});
window.addEventListener('blur',()=>{pongInput.releaseAll();$$('[data-pong]').forEach(x=>x.classList.remove('pressed'))});
$('#run-array').onclick=async()=>{try{let raw=$('#array-input').value.trim(),values=raw?raw.split(',').map(x=>{x=x.trim();if(!/^\d+$/.test(x))throw Error('Введите целые неотрицательные числа через запятую');return Number(x)}):[];await start('array',{values});let s=await step(20000,0,0);if(s){$('#array-result').textContent=s.ram.slice(0,values.length).join(', ')||'Пустой массив';if(!s.halt)notice('Программа ещё не остановилась');else notice('Программа выполнена на процессоре')}}catch(e){notice(e.message)}};
$('#assemble').onclick=async()=>{try{const d=await api('/api/assemble',{source:$('#source').value});$('#machine').textContent=(d.text.map(x=>`${hex(x.addr,3)}  ${x.word}`).join('\n')||'Нет инструкций')+(d.data.length?'\n\nRAM\n'+d.data.map(x=>`${hex(x.addr,3)}  ${x.word}`).join('\n'):'')}catch(e){notice(e.message)}};
$('#run-custom').onclick=async()=>{try{await start('custom',{source:$('#source').value});running=true;render();showTab('schema')}catch(e){}};
$('#sim-run').onclick=async()=>{try{if(!mode)await start('pong');running=true;render()}catch(e){}};
$('#sim-pause').onclick=()=>{running=false;render()};$('#sim-cycle').onclick=async()=>{running=false;if(!mode)await start('pong');await step(1)};
$('#sim-inst').onclick=async()=>{running=false;if(!mode)await start('pong');if(busy)return;busy=true;try{state=await api('/api/instruction',{pong:pongInput.held,bcd:0});render()}catch(e){notice(e.message)}finally{busy=false}};
const canvas=$('#schema-scroll');
let svgWidth=1400, dragStart=null, didDrag=false;
function changeZoom(factor, clientX, clientY){
  const old=svgWidth, rect=canvas.getBoundingClientRect();
  const x=clientX===undefined?rect.width/2:clientX-rect.left;
  const y=clientY===undefined?rect.height/2:clientY-rect.top;
  svgWidth=Math.max(700,Math.min(5000,old*factor));
  const scale=svgWidth/old;
  $('#diagram').style.width=svgWidth+'px';
  canvas.scrollLeft=(canvas.scrollLeft+x)*scale-x;
  canvas.scrollTop=(canvas.scrollTop+y)*scale-y;
  $('#zoom-label').textContent=Math.round(svgWidth/1400*100)+'%';
}
$('#zoom-in').onclick=()=>changeZoom(1.25);
$('#zoom-out').onclick=()=>changeZoom(1/1.25);
canvas.addEventListener('wheel',e=>{e.preventDefault();changeZoom(e.deltaY<0?1.12:1/1.12,e.clientX,e.clientY)},{passive:false});
canvas.addEventListener('dragstart',e=>e.preventDefault());
canvas.addEventListener('pointerdown',e=>{
  if(e.button!==0)return;
  dragStart={x:e.clientX,y:e.clientY,left:canvas.scrollLeft,top:canvas.scrollTop,id:e.pointerId};
  didDrag=false;
});
canvas.addEventListener('pointermove',e=>{
  if(!dragStart||e.pointerId!==dragStart.id)return;
  const dx=e.clientX-dragStart.x,dy=e.clientY-dragStart.y;
  if(!didDrag&&Math.hypot(dx,dy)>4){didDrag=true;canvas.setPointerCapture(e.pointerId);canvas.classList.add('dragging')}
  if(didDrag){canvas.scrollLeft=dragStart.left-dx;canvas.scrollTop=dragStart.top-dy}
});
function endDrag(e){if(!dragStart||e.pointerId!==dragStart.id)return;dragStart=null;canvas.classList.remove('dragging')}
canvas.addEventListener('pointerup',endDrag);
canvas.addEventListener('pointercancel',endDrag);
canvas.addEventListener('click',e=>{if(didDrag){e.preventDefault();e.stopPropagation();didDrag=false}},{capture:true});

async function loadDiagram(){let text=await (await fetch('/schema.drawio')).text();let xml=new DOMParser().parseFromString(text,'application/xml');let svg=$('#diagram'),ns='http://www.w3.org/2000/svg';for(const [id,data] of Object.entries(desc)){let cell=xml.querySelector(`mxCell[id="${id}"]`);let g=cell?.querySelector('mxGeometry');if(!g)continue;let r=document.createElementNS(ns,'rect');for(const attr of ['x','y','width','height'])r.setAttribute(attr,g.getAttribute(attr)||'0');r.classList.add('hotspot');r.dataset.id=id;let title=document.createElementNS(ns,'title');title.textContent=data[0];r.append(title);r.addEventListener('click',()=>{selected=id;$$('.hotspot,.wire').forEach(x=>x.classList.toggle('selected',x.dataset.id===id));inspect()});svg.append(r)}
for(const [id,data] of Object.entries(wires)){
 const cell=xml.querySelector(`mxCell[id="${id}"]`), g=cell?.querySelector('mxGeometry');if(!g)continue;
 const source=g.querySelector('mxPoint[as="sourcePoint"]'), target=g.querySelector('mxPoint[as="targetPoint"]');if(!source||!target)continue;
 const points=[source,...g.querySelectorAll('Array[as="points"] > mxPoint'),target];
 const line=document.createElementNS(ns,'polyline');line.setAttribute('points',points.map(p=>`${p.getAttribute('x')},${p.getAttribute('y')}`).join(' '));line.classList.add('wire');line.dataset.id=id;
 const title=document.createElementNS(ns,'title');title.textContent=data[0];line.append(title);line.addEventListener('click',()=>{selected=id;$$('.hotspot,.wire').forEach(x=>x.classList.toggle('selected',x.dataset.id===id));inspect()});svg.append(line);
}}
loadDiagram().catch(()=>notice('Не удалось загрузить схему'));
