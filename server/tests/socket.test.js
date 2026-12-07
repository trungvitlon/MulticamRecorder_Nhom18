const { test } = require('node:test');
const assert = require('node:assert/strict');
const http = require('node:http');
const jwt = require('jsonwebtoken');
const { randomBytes } = require('node:crypto');
const { Server } = require('socket.io');
const { io: connect } = require('socket.io-client');
const setup = require('../src/socket/room.socket');
const { dispatchRecordingCommand } = require('../src/socket/recording-dispatch');

// Real network sockets, isolated repository fixtures; no Prisma/database or app startup.
test('authenticated room control and signaling boundaries', async t => {
  const secret = randomBytes(32).toString('hex');
  const users = new Map(['host','other-host','remote','outsider'].map(id => [id,{ id, role: id.includes('host')?'CONTROLLER':'REMOTE' }]));
  const devices = new Map([...users.keys()].map(id => [`${id}_phone`,{ userId:id,isActive:true }]));
  const rooms = [{id:'r1',roomCode:'ABC123',controllerId:'host',status:'OPEN'}, {id:'r2',roomCode:'DEF456',controllerId:'other-host',status:'OPEN'}];
  const members = [{id:'m1',userId:'remote',roomId:'r1',status:'READY',cameraLabel:'Left',batteryLevel:0,lens:'BACK'},
    {id:'m2',userId:'outsider',roomId:'r2',status:'READY',cameraLabel:'Other',batteryLevel:90,lens:'BACK'}];
  const prisma={user:{findUnique:async({where})=>users.get(where.id)},deviceToken:{findUnique:async({where})=>devices.get(where.id)},
    room:{findUnique:async({where})=>rooms.find(r=>r.roomCode===where.roomCode)},roomParticipant:{findUnique:async({where})=>(() => { const member=members.find(m=>m.id===where.id);return member?{...member,room:rooms.find(r=>r.id===member.roomId)}:null; })()}};
  const server=http.createServer(),io=new Server(server,{transports:['websocket']});
  setup(io,{prisma,jwtSecret:secret});
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  const url='http://127.0.0.1:'+server.address().port;
  const sockets=[];
  const token=id=>jwt.sign({id,device_id:'phone',role:'CONTROLLER'},secret,{expiresIn:'1h'});
  const event=(socket,name,action)=>new Promise((resolve,reject)=>{
    const timer=setTimeout(()=>reject(new Error('Timeout '+name)),2500);
    socket.once(name,data=>{clearTimeout(timer);resolve(data);});action();
  });
  const client=async(id)=>{
    const socket=connect(url,{transports:['websocket'],autoConnect:false,reconnection:false,auth:id?{token:token(id)}:{}});
    sockets.push(socket);return socket;
  };
  const open=async id=>{const socket=await client(id);await event(socket,'connect',()=>socket.connect());return socket;};
  const emit=(socket,name,payload)=>new Promise((resolve,reject)=>{
    socket.timeout(2500).emit(name,payload,(err,result)=>err?reject(err):resolve(result));
  });
  try {
    await t.test('missing and forged tokens cannot connect',async()=>{
      const missing=await client();await event(missing,'connect_error',()=>missing.connect());
      const forged=await client('host');forged.auth={token:jwt.sign({id:'host',device_id:'phone'},'wrong-secret')};
      await event(forged,'connect_error',()=>forged.connect());
    });
    const host=await open('host'),remote=await open('remote'),other=await open('other-host'),outsider=await open('outsider');
    await t.test('only the actual room owner can open the host channel',async()=>{
      assert.equal((await emit(host,'HOST_OPEN_ROOM',{roomCode:'ABC123'})).ok,true);
      assert.equal((await emit(remote,'HOST_OPEN_ROOM',{roomCode:'ABC123'})).ok,false);
      assert.equal((await emit(other,'HOST_OPEN_ROOM',{roomCode:'ABC123'})).ok,false);
      assert.equal((await emit(host,'HOST_OPEN_ROOM',null)).ok,false);
    });
    await t.test('remote must own the active REST membership',async()=>{
      assert.equal((await emit(remote,'REMOTE_JOIN_SOCKET',{roomCode:'ABC123',memberId:'m2'})).ok,false);
      assert.equal((await emit(remote,'REMOTE_JOIN_SOCKET',{roomCode:'ABC123',memberId:'m1',cameraName:'spoofed'})).ok,true);
      assert.equal((await emit(other,'HOST_OPEN_ROOM',{roomCode:'DEF456'})).ok,true);
      assert.equal((await emit(outsider,'REMOTE_JOIN_SOCKET',{roomCode:'DEF456',memberId:'m2'})).ok,true);
    });
    await t.test('signaling reaches only an authorized opposite role in the same room',async()=>{
      assert.equal((await emit(remote,'WEBRTC_SIGNAL',{targetSocketId:outsider.id,signal:{type:'offer'}})).ok,false);
      const received=event(host,'WEBRTC_SIGNAL',()=>{});
      assert.equal((await emit(remote,'WEBRTC_SIGNAL',{targetSocketId:host.id,signal:{type:'offer',sdp:'test'}})).ok,true);
      assert.equal((await received).fromSocketId,remote.id);
    });
    await t.test('camera commands are delivered only to the selected enrolled remote', async () => {
      const sent = [];
      const listeners = [host,remote,outsider].map(socket => {
        const listener = command => sent.push({ id:socket.id, command });
        socket.on('COMMAND_PUSH',listener);return {socket,listener};
      });
      try {
        const received = event(remote,'COMMAND_PUSH',()=>{});
        await dispatchRecordingCommand(io,'ABC123',{command_id:'selected',type:'start_record',target_members:['m1']},{prisma,jwtSecret:secret});
        assert.equal((await received).command_id,'selected');
        await dispatchRecordingCommand(io,'ABC123',{command_id:'not-selected',type:'stop_record',target_members:['m2']},{prisma,jwtSecret:secret});
        // Acknowledged round trip flushes prior queued events on the selected socket.
        await emit(remote,'REMOTE_CAM_STATE',{isCamOn:true});
        assert.deepEqual(sent.map(item=>item.command.command_id),['selected']);
      } finally {listeners.forEach(({socket,listener})=>socket.off('COMMAND_PUSH',listener));}
    });
    await t.test('invalid camera data and revoked membership are rejected',async()=>{
      assert.equal((await emit(remote,'REMOTE_CAM_STATE',{isCamOn:'yes'})).ok,false);
      assert.equal((await emit(remote,'REMOTE_CAM_STATE',{isCamOn:true,lens:'FRONT'})).ok,true);
      members[0].status='KICKED';
      assert.equal((await emit(remote,'WEBRTC_SIGNAL',{targetSocketId:host.id,signal:{type:'offer'}})).ok,false);
      members[0].status='READY';devices.get('remote_phone').isActive=false;
      assert.equal((await emit(remote,'REMOTE_CAM_STATE',{isCamOn:true})).ok,false);
    });
    await t.test('closed rooms cannot be opened',async()=>{
      rooms[1].status='CLOSED';assert.equal((await emit(other,'HOST_OPEN_ROOM',{roomCode:'DEF456'})).ok,false);
    });
  } finally {sockets.forEach(socket=>socket.disconnect());await new Promise(resolve=>io.close(resolve));}
});