const os = require('os');

exports.getLocalIpAddress = () => {
  const interfaces = os.networkInterfaces();
  for (const name of Object.keys(interfaces)) {
    if (
      name.toLowerCase().includes('wsl') ||
      name.toLowerCase().includes('virtual') ||
      name.toLowerCase().includes('vethernet')
    ) {
      continue;
    }
    for (const iface of interfaces[name]) {
      if (iface.family === 'IPv4' && !iface.internal) {
        return iface.address;
      }
    }
  }
  return 'localhost';
};

exports.getPublicBaseUrl = (req) => {
  if (process.env.PUBLIC_URL) {
    return process.env.PUBLIC_URL.replace(/\/+$/, '');
  }
  const forwardedProto = req?.headers?.['x-forwarded-proto'];
  const proto = forwardedProto ? forwardedProto.split(',')[0].trim() : (req?.protocol || 'http');
  const host = req?.headers?.['x-forwarded-host'] || req?.get?.('host');
  if (host) {
    return `${proto}://${host}`;
  }
  return `http://${exports.getLocalIpAddress()}:${process.env.PORT || 5000}`;
};

exports.generateRoomCode = () => {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  let code = '';
  for (let i = 0; i < 6; i++) {
    code += chars.charAt(Math.floor(Math.random() * chars.length));
  }
  return code;
};