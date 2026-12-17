/**
 * CrabSense — upload media vào một folder Google Drive do tài khoản Gmail sở hữu.
 * Apps Script chạy dưới tài khoản Gmail của chủ folder nên không bị quota 0
 * của service account. Body POST từ BE gồm secret, filename, mimeType,
 * dataBase64, folderPath và shareAnyone.
 */
var FOLDER_ID = '1mgGZM-vmWg_Hqv3EOGtAiNKzS54nb5zR';
var UPLOAD_SECRET = 'CHANGE_ME_TO_A_LONG_RANDOM_SECRET';

var MAX_BYTES = 10 * 1024 * 1024;
var ALLOWED_MIME = {
  'image/jpeg': true,
  'image/png': true,
  'image/webp': true,
  'image/gif': true,
  'text/csv': true,
  'application/json': true,
  'text/plain': true
};

function doPost(e) {
  try {
    var body = JSON.parse(e.postData.contents || '{}');
    if (!UPLOAD_SECRET || UPLOAD_SECRET === 'CHANGE_ME_TO_A_LONG_RANDOM_SECRET') {
      return _json({ success: false, message: 'Server secret chưa cấu hình' });
    }
    if (!body.secret || body.secret !== UPLOAD_SECRET) {
      return _json({ success: false, message: 'Unauthorized' });
    }
    if (!body.dataBase64 || typeof body.dataBase64 !== 'string') {
      return _json({ success: false, message: 'Thiếu dataBase64' });
    }

    var mimeType = body.mimeType || 'application/octet-stream';
    if (!ALLOWED_MIME[mimeType]) {
      return _json({ success: false, message: 'MIME không cho phép' });
    }

    var bytes = Utilities.base64Decode(body.dataBase64);
    if (bytes.length > MAX_BYTES) {
      return _json({ success: false, message: 'File quá lớn (tối đa 10 MB)' });
    }

    var filename = _safeFilename(body.filename);
    var folder = _folderForPath(body.folderPath);
    var file = folder.createFile(Utilities.newBlob(bytes, mimeType, filename));
    // Restricted uploads stay private. Public access is opt-in for legacy
    // public media only.
    if (body.shareAnyone === true) {
      file.setSharing(DriveApp.Access.ANYONE, DriveApp.Permission.VIEW);
    }
    return _json({
      success: true,
      fileId: file.getId(),
      name: file.getName(),
      url: file.getUrl()
    });
  } catch (err) {
    return _json({ success: false, message: String(err) });
  }
}

function doGet() {
  return _json({
    ok: true,
    folderId: FOLDER_ID,
    message: 'CrabSense Drive upload webhook (requires secret on POST)'
  });
}

function _folderForPath(path) {
  var folder = DriveApp.getFolderById(FOLDER_ID);
  var parts = (path || '').toString().split('/');
  for (var i = 0; i < parts.length; i++) {
    var name = parts[i].trim();
    if (!name) continue;
    if (!/^[A-Za-z0-9._ -]{1,100}$/.test(name)) {
      throw new Error('Đường dẫn folder không hợp lệ');
    }
    var matches = folder.getFoldersByName(name);
    folder = matches.hasNext() ? matches.next() : folder.createFolder(name);
  }
  return folder;
}

function _safeFilename(name) {
  var raw = (name || ('report_' + Date.now() + '.csv')).toString();
  raw = raw.replace(/[\\\/\?\*\|<>":]/g, '_');
  if (raw.length > 120) raw = raw.substring(0, 120);
  return raw;
}

function _json(obj) {
  return ContentService
    .createTextOutput(JSON.stringify(obj))
    .setMimeType(ContentService.MimeType.JSON);
}
