/**
 * Shared portal runtime: session storage, API calls, and small UI helpers.
 *
 * The portal is served by the same Express app that serves /api, so every
 * request here is same-origin and paths can stay relative.
 */

(function (global) {
  'use strict';

  var STORAGE_KEY = 'pos_portal_session';

  // ── Session ───────────────────────────────────────────
  // The JWT lives in localStorage because the portal is a set of plain static
  // pages with no server-side session; each page load reads it back and every
  // API call re-attaches it as a Bearer header.

  var Session = {
    save: function (token, user) {
      localStorage.setItem(STORAGE_KEY, JSON.stringify({ token: token, user: user }));
    },

    read: function () {
      try {
        var raw = localStorage.getItem(STORAGE_KEY);
        return raw ? JSON.parse(raw) : null;
      } catch (error) {
        return null;
      }
    },

    clear: function () {
      localStorage.removeItem(STORAGE_KEY);
    },

    token: function () {
      var session = Session.read();
      return session && session.token ? session.token : null;
    },

    user: function () {
      var session = Session.read();
      return session && session.user ? session.user : null;
    },
  };

  // ── API ───────────────────────────────────────────────

  /**
   * Thrown for any non-2xx response. Carries the HTTP status so callers can
   * tell "you typed something wrong" (409) from "the server broke" (500).
   */
  function ApiError(message, status) {
    this.name = 'ApiError';
    this.message = message;
    this.status = status;
  }
  ApiError.prototype = Object.create(Error.prototype);

  function request(method, path, body) {
    var options = {
      method: method,
      headers: { 'Content-Type': 'application/json' },
    };

    var token = Session.token();
    if (token) options.headers.Authorization = 'Bearer ' + token;
    var user = Session.user();
    var bizId = user && user.business_id;
    if (!bizId) {
      try {
        var sp = new URLSearchParams(window.location.search);
        bizId = sp.get('business_id') || sp.get('businessId');
      } catch (_) {}
    }
    if (bizId) options.headers['X-Business-Id'] = String(bizId);
    if (body !== undefined) options.body = JSON.stringify(body);

    return fetch(path, options).then(function (response) {
      // An expired or tampered token invalidates the whole page, not just this
      // call, so the session is dropped and the user is sent back to sign in
      // rather than being left on a screen that can no longer load anything.
      if (response.status === 401) {
        Session.clear();
        if (!/\/portal\/?(index\.html)?$/.test(location.pathname)) {
          location.replace('index.html');
        }
        throw new ApiError('Your session has expired. Please sign in again.', 401);
      }

      return response
        .json()
        .catch(function () {
          throw new ApiError('The server returned an unreadable response.', response.status);
        })
        .then(function (payload) {
          if (!response.ok || payload.success === false) {
            throw new ApiError(
              payload.message || 'Something went wrong. Please try again.',
              response.status
            );
          }
          return payload;
        });
    }, function () {
      throw new ApiError('Cannot reach the server. Check that it is running.', 0);
    });
  }

  function fetchBlob(path, opts) {
    opts = opts || {};
    var options = {
      method: opts.method || 'GET',
      headers: {},
    };

    var token = Session.token();
    if (token) options.headers.Authorization = 'Bearer ' + token;
    var user = Session.user();
    var bizId = user && user.business_id;
    if (!bizId) {
      try {
        var sp = new URLSearchParams(window.location.search);
        bizId = sp.get('business_id') || sp.get('businessId');
      } catch (_) {}
    }
    if (bizId) options.headers['X-Business-Id'] = String(bizId);
    if (opts.body !== undefined) {
      options.headers['Content-Type'] = 'application/json';
      options.body = JSON.stringify(opts.body);
    }

    return fetch(path, options).then(function (response) {
      if (response.status === 401) {
        Session.clear();
        if (!/\/portal\/?(index\.html)?$/.test(location.pathname)) {
          location.replace('index.html');
        }
        throw new ApiError('Your session has expired. Please sign in again.', 401);
      }

      if (!response.ok) {
        return response
          .json()
          .catch(function () { return {}; })
          .then(function (errJson) {
            throw new ApiError(
              (errJson && errJson.message) || opts.fallbackError || 'Failed to download file.',
              response.status
            );
          });
      }

      var contentDisp = response.headers.get('Content-Disposition') || '';
      var match = contentDisp.match(/filename\*?=(?:UTF-8''|")?([^";\r\n]+)"?/i);
      var filename = match && match[1] ? decodeURIComponent(match[1]) : 'download.xlsx';
      return response.blob().then(function (blob) {
        return { blob: blob, filename: filename };
      });
    }, function () {
      throw new ApiError('Cannot reach the server. Check that it is running.', 0);
    });
  }

  function uploadFormData(path, formData) {
    var options = {
      method: 'POST',
      headers: {},
      body: formData,
    };

    var token = Session.token();
    if (token) options.headers.Authorization = 'Bearer ' + token;
    var user = Session.user();
    var bizId = user && user.business_id;
    if (!bizId) {
      try {
        var sp = new URLSearchParams(window.location.search);
        bizId = sp.get('business_id') || sp.get('businessId');
      } catch (_) {}
    }
    if (bizId) options.headers['X-Business-Id'] = String(bizId);

    return fetch(path, options).then(function (response) {
      if (response.status === 401) {
        Session.clear();
        if (!/\/portal\/?(index\.html)?$/.test(location.pathname)) {
          location.replace('index.html');
        }
        throw new ApiError('Your session has expired. Please sign in again.', 401);
      }

      return response
        .json()
        .catch(function () {
          throw new ApiError('The server returned an unreadable response.', response.status);
        })
        .then(function (payload) {
          if (!response.ok || payload.success === false) {
            throw new ApiError(
              payload.message || 'Something went wrong. Please try again.',
              response.status
            );
          }
          return payload;
        });
    }, function () {
      throw new ApiError('Cannot reach the server. Check that it is running.', 0);
    });
  }

  var Api = {
    get: function (path) {
      return request('GET', path);
    },
    post: function (path, body) {
      return request('POST', path, body);
    },
    put: function (path, body) {
      return request('PUT', path, body);
    },
    patch: function (path, body) {
      return request('PATCH', path, body);
    },
    del: function (path) {
      return request('DELETE', path);
    },
    fetchBlob: fetchBlob,
    uploadFormData: uploadFormData,
  };

  // ── Helpers ───────────────────────────────────────────

  /** Escape anything that goes into innerHTML — names and emails are user input. */
  function escapeHtml(value) {
    if (value === null || value === undefined) return '';
    return String(value)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function formatDate(value) {
    if (!value) return '—';
    var date = new Date(value);
    if (isNaN(date.getTime())) return '—';
    return date.toLocaleDateString(undefined, {
      day: '2-digit',
      month: 'short',
      year: 'numeric',
    });
  }

  function initials(name) {
    var text = String(name || '?').trim();
    return text ? text.charAt(0) : '?';
  }

  /** Transient confirmation / error message in the bottom-right corner. */
  function toast(message, type) {
    var stack = document.querySelector('.toast-stack');
    if (!stack) {
      stack = document.createElement('div');
      stack.className = 'toast-stack';
      document.body.appendChild(stack);
    }

    var node = document.createElement('div');
    node.className = 'toast' + (type === 'error' ? ' error' : '');
    // Worded rather than pictured. The two glyphs this replaces were the only
    // thing separating a confirmation from a failure, at the size an emoji
    // renders, in the corner of the screen.
    node.innerHTML =
      '<span class="toast-tag">' + (type === 'error' ? 'Error' : 'Done') +
      '</span><span>' + escapeHtml(message) + '</span>';
    stack.appendChild(node);

    setTimeout(function () {
      node.remove();
    }, 3600);
  }

  global.Portal = {
    Session: Session,
    Api: Api,
    ApiError: ApiError,
    escapeHtml: escapeHtml,
    formatDate: formatDate,
    initials: initials,
    toast: toast,
  };
})(window);
