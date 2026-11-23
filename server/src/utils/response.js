exports.sendCode = (res, statusObj, data = null, customMessage = null) => {
  return res.status(statusObj.http).json({
    code: statusObj.code,
    message: customMessage || statusObj.message,
    data
  });
};

exports.sendSuccess = (res, code = 200, message = 'OK', data = null) => {
  return res.status(code).json({ code: 1000, message, data });
};

exports.sendError = (res, code = 400, message = 'Error', data = null) => {
  return res.status(code).json({ code, message, data });
};