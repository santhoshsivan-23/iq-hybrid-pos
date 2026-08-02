/**
 * Optional authentication.
 *
 * Decodes `Authorization: Bearer <token>` when one is present and attaches
 * `req.user`, but lets the request through when it is absent or invalid.
 *
 * The order routes predate the auth system and are still called without a
 * token by parts of the POS. Making them hard-require one would break those
 * callers, so instead the token is used when offered — that is what lets an
 * order record who rang it up, while an older client keeps working and simply
 * stores no user.
 *
 * Never use this to guard anything. A route that must not serve anonymous
 * callers needs requireAuth, which rejects rather than shrugs.
 */

const jwt = require('jsonwebtoken');
require('dotenv').config();

function attachUser(req, res, next) {
  const header = req.headers.authorization || '';
  const [scheme, token] = header.split(' ');

  if (scheme !== 'Bearer' || !token) return next();

  try {
    const payload = jwt.verify(token, process.env.JWT_SECRET);
    req.user = {
      id: payload.id,
      business_id: payload.business_id,
      username: payload.username,
      role: payload.role,
    };
  } catch (error) {
    // An expired token is treated exactly like no token: the request proceeds
    // anonymously rather than failing, since these routes allow that.
  }

  return next();
}

module.exports = { attachUser };
