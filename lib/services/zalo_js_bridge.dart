import 'dart:convert';

class ZaloJsBridge {
  static const String desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';

  static const String initScript = r'''
(function() {
  if (window.__zaloWatchInjected) return;
  window.__zaloWatchInjected = true;

  function postToFlutter(payload) {
    try {
      var serialized = JSON.stringify(payload);
      if (window.flutter_inappwebview && typeof window.flutter_inappwebview.callHandler === 'function') {
        window.flutter_inappwebview.callHandler('ZaloBridge', serialized);
      } else if (window.ZaloBridge && typeof window.ZaloBridge.postMessage === 'function') {
        window.ZaloBridge.postMessage(serialized);
      }
    } catch (e) {}
  }

  window.__zaloWatchScanConversations = function() {
    try {
      var items = document.querySelectorAll('.conv-item, [data-id^="div_Tab_"], #conversationListId [role="listitem"]');
      var results = [];
      var seen = {};
      items.forEach(function(el, idx) {
        var nameEl = el.querySelector('.conv-item-title__name, .truncate, [class*="conv-name"], [class*="title"]');
        var name = nameEl ? (nameEl.innerText || '').trim() : '';
        if (!name) return;
        if (seen[name]) return;
        seen[name] = true;

        var msgEl = el.querySelector('.conv-item-body__main, .conv-message, [class*="last-msg"], [class*="preview"]');
        var preview = msgEl ? (msgEl.innerText || '').trim() : '';

        var badgeEl = el.querySelector('.conv-unread, .unread-count, [class*="badge"]');
        var unread = badgeEl ? parseInt((badgeEl.innerText || '0').replace(/\D/g, ''), 10) || 0 : 0;

        var isGroup = !!el.querySelector('[class*="group"], .fa-users, [data-id*="Group"]') || name.indexOf(',') !== -1;

        results.push({
          id: name,
          name: name,
          isGroup: isGroup,
          lastMessagePreview: preview,
          unreadCount: unread
        });
      });

      postToFlutter({ type: 'conversations', items: results });
      return results.length;
    } catch (e) {
      postToFlutter({ type: 'error', message: 'scanConversations: ' + e.message });
      return 0;
    }
  };

  window.__zaloWatchScanActiveChat = function() {
    try {
      var headerEl = document.querySelector(
        '[data-id="lbl_ChatHeader_Title"], #header .header-title, header .truncate, .chat-header-title, .header__title'
      );
      var targetName = headerEl ? (headerEl.innerText || '').trim() : '';
      if (!targetName) {
        postToFlutter({ type: 'active_chat', targetName: '', messages: [] });
        return 0;
      }

      var msgNodes = document.querySelectorAll(
        '[id^="bb_msg_"], .chat-item, [data-id^="div_ReceivedMsg_"], [data-id^="div_SentMsg_"]'
      );
      var messages = [];
      var startIdx = Math.max(0, msgNodes.length - 30);

      for (var i = startIdx; i < msgNodes.length; i++) {
        var node = msgNodes[i];
        var msgId = node.id || ('msg_' + i + '_' + (node.innerText || '').slice(0, 24));
        var isSelf = node.classList.contains('me') ||
                     (node.getAttribute('data-id') || '').indexOf('SentMsg') !== -1 ||
                     !!node.closest('.me');

        var senderEl = node.querySelector('.message-sender-name, .chat-sender, [class*="sender-name"]');
        var sender = isSelf ? 'Tôi' : (senderEl ? (senderEl.innerText || '').trim() : targetName);

        var timeEl = node.querySelector('.card-send-time__sendTime, .chat-time, [class*="time"]');
        var timeLabel = timeEl ? (timeEl.innerText || '').trim() : '';

        var textEl = node.querySelector('.text, .card--text, [data-id="div_ReceivedMsg_Text"], [data-id="div_SentMsg_Text"]');
        var text = textEl ? (textEl.innerText || '').trim() : (node.innerText || '').trim();

        var attachments = [];
        var fileCards = node.querySelectorAll('.card--file, [class*="file-message"], a[download], a[href*="zdn.vn"], a[href*="blob:"]');
        fileCards.forEach(function(fc) {
          var fNameEl = fc.querySelector('.file-message__name, .file-name, [class*="file-name"], [title]');
          var fName = fNameEl ? ((fNameEl.getAttribute('title') || fNameEl.innerText || '').trim()) : '';
          var href = fc.getAttribute('href') || (fc.querySelector('a') ? fc.querySelector('a').getAttribute('href') : '') || '';
          if (!fName && href) {
            fName = href.split('/').pop().split('?')[0] || 'attachment';
          }
          if (fName || href) {
            attachments.push({ name: fName || 'file', url: href, mimeType: '', sizeLabel: '' });
          }
        });

        var imgs = node.querySelectorAll('img[src*="zdn.vn"], img[src^="blob:"]');
        imgs.forEach(function(img, imgIdx) {
          var src = img.getAttribute('src') || '';
          if (src && img.width > 60 && img.height > 60) {
            attachments.push({ name: 'image_' + i + '_' + imgIdx + '.jpg', url: src, mimeType: 'image/jpeg', sizeLabel: '' });
          }
        });

        if (text || attachments.length > 0) {
          messages.push({
            id: msgId,
            targetName: targetName,
            sender: sender,
            text: text,
            timeLabel: timeLabel,
            isSelf: isSelf,
            attachments: attachments
          });
        }
      }

      postToFlutter({
        type: 'active_chat',
        targetName: targetName,
        messages: messages
      });
      return messages.length;
    } catch (e) {
      postToFlutter({ type: 'error', message: 'scanActiveChat: ' + e.message });
      return 0;
    }
  };

  window.__zaloWatchFetchFileBase64 = async function(fileUrl, fileName, targetName, sender) {
    try {
      var res = await fetch(fileUrl, { credentials: 'include' });
      var blob = await res.blob();
      var reader = new FileReader();
      reader.onloadend = function() {
        var dataUrl = reader.result || '';
        var base64 = dataUrl.toString().split(',')[1] || '';
        postToFlutter({
          type: 'file_data',
          fileName: fileName,
          mimeType: blob.type || '',
          targetName: targetName,
          sender: sender,
          base64: base64
        });
      };
      reader.readAsDataURL(blob);
    } catch (e) {
      postToFlutter({ type: 'error', message: 'fetchFile: ' + e.message });
    }
  };

  window.__zaloWatchSendReply = function(replyText) {
    try {
      var input = document.querySelector('#richInput, div[contenteditable="true"][id*="input"], div[contenteditable="true"]');
      if (!input) {
        postToFlutter({ type: 'error', message: 'Không tìm thấy ô nhập tin nhắn Zalo Web.' });
        return false;
      }
      input.focus();
      document.execCommand('selectAll', false, null);
      document.execCommand('insertText', false, replyText);

      setTimeout(function() {
        var sendBtn = document.querySelector(
          '[data-id="btn_Send_Msg"], .send-btn-chatbar, button[title*="Gửi"], .fa-send-o, .z-send-btn'
        );
        if (sendBtn) {
          sendBtn.click();
        } else {
          var enterEvt = new KeyboardEvent('keydown', {
            bubbles: true, cancelable: true, keyCode: 13, which: 13, key: 'Enter'
          });
          input.dispatchEvent(enterEvt);
        }
        postToFlutter({ type: 'reply_sent', text: replyText });
      }, 180);
      return true;
    } catch (e) {
      postToFlutter({ type: 'error', message: 'sendReply: ' + e.message });
      return false;
    }
  };

  window.__zaloWatchOpenConversation = function(targetName) {
    try {
      var items = document.querySelectorAll('.conv-item, [data-id^="div_Tab_"], #conversationListId [role="listitem"]');
      for (var i = 0; i < items.length; i++) {
        var el = items[i];
        if ((el.innerText || '').indexOf(targetName) !== -1) {
          el.click();
          return true;
        }
      }
      return false;
    } catch (e) {
      return false;
    }
  };
})();
''';

  static String buildFetchFileCall({
    required String url,
    required String fileName,
    required String targetName,
    required String sender,
  }) {
    return 'window.__zaloWatchFetchFileBase64(${jsonEncode(url)}, ${jsonEncode(fileName)}, ${jsonEncode(targetName)}, ${jsonEncode(sender)});';
  }

  static String buildSendReplyCall(String replyText) {
    return 'window.__zaloWatchSendReply(${jsonEncode(replyText)});';
  }

  static String buildOpenConversationCall(String targetName) {
    return 'window.__zaloWatchOpenConversation(${jsonEncode(targetName)});';
  }
}
