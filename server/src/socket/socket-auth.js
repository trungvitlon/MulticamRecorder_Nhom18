const jwt = require('jsonwebtoken');

// Reuse the existing device-login records; never trust client-declared roles.
async function verifySocketToken(token, prisma, secret) {
  if (!secret || typeof token !== 'string' || token.length > 8192) throw new Error('Unauthorized');
  const claims = jwt.verify(token, secret, { algorithms: ['HS256'] });
  if (!claims || typeof claims !== 'object' || typeof claims.id !== 'string' ||
      typeof claims.device_id !== 'string' || !claims.device_id.trim()) throw new Error('Unauthorized');
  const user = await prisma.user.findUnique({ where: { id: claims.id } });
  const device = await prisma.deviceToken.findUnique({ where: { id: `${claims.id}_${claims.device_id.trim()}` } });
  if (!user || !['CONTROLLER', 'REMOTE'].includes(user.role) || !device?.isActive || device.userId !== user.id) {
    throw new Error('Unauthorized');
  }
  return { ...claims, role: user.role };
}
module.exports = { verifySocketToken };