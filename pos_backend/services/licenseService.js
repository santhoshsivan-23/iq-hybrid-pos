/**
 * License checks for the login path.
 *
 * The license belongs to the *business*, not to whoever is signing in, and the
 * row that carries it is the business's Admin. Every login therefore resolves
 * the Admin row first and judges that date — otherwise a cashier created after
 * the license lapsed would sail through with an empty `expiration_date` of
 * their own while the owner was locked out.
 */
const db = require('../config/db');
const registry = require('./customerRegistry');
const { toDateString, isExpired, daysRemaining } = require('../utils/license');

/**
 * The Admin row that holds `businessId`'s license.
 *
 * Registration creates exactly one Admin per business and the portal cannot
 * create a second, but `ORDER BY id` pins the answer to the original owner if
 * one is ever added by hand.
 */
async function findLicenseHolder(businessId) {
  if (!businessId) return null;

  try {
    const [bizRows] = await db.execute(
      `SELECT b.id, b.business_id, b.customer_id, b.company_name, b.owner_name,
              COALESCE(u.username, b.owner_name) AS username,
              b.email, b.phone, b.expiration_date, b.renewal_status
         FROM businesses b
         LEFT JOIN users u ON u.business_id = b.business_id AND u.role = 'Admin'
        WHERE b.business_id = ?
        LIMIT 1`,
      [businessId]
    );

    if (bizRows.length > 0) {
      return bizRows[0];
    }
  } catch (_) {}

  const [rows] = await db.execute(
    `SELECT id, business_id, customer_id, company_name, owner_name, username,
            email, phone, expiration_date, renewal_status
       FROM users
      WHERE business_id = ? AND role = 'Admin'
      ORDER BY id ASC
      LIMIT 1`,
    [businessId]
  );

  return rows[0] || null;
}

/**
 * Pulls an approved renewal down from Firestore into MySQL.
 *
 * Only called when the license has actually expired and the customer has a
 * renewal outstanding — that pairing is what keeps normal logins free of any
 * Firestore traffic. Returns the new expiration date, or null when the admin
 * has not approved yet.
 *
 * A Firestore failure here returns null rather than throwing: the customer is
 * no worse off than before the call, and they see "license expired" instead of
 * a server error.
 */
async function syncApprovedRenewal(holder) {
  if (!holder || !holder.customer_id) return null;

  let record;
  try {
    record = await registry.getByCustomerId(holder.customer_id);
  } catch (error) {
    console.error('License renewal sync failed:', error.message);
    return null;
  }

  if (!record) return null;

  const approved = record.renewalStatus === registry.RENEWAL.approved;
  const newExpiration = toDateString(record.expirationDate);

  // An approval with no new date, or one that is still in the past, is not
  // something to write — the customer stays expired and can ask again.
  if (!approved || !newExpiration || isExpired(newExpiration)) {
    if (record.renewalStatus === registry.RENEWAL.rejected) {
      await db.execute(
        "UPDATE users SET renewal_status = 'Rejected' WHERE id = ?",
        [holder.id]
      );
    }
    return null;
  }

  // Update businesses base table
  try {
    await db.execute(
      "UPDATE businesses SET expiration_date = ?, renewal_status = 'None' WHERE business_id = ?",
      [newExpiration, holder.business_id]
    );
  } catch (_) {}

  // Every user of the business gets the new date so any row read later agrees
  // with the Admin's.
  await db.execute(
    "UPDATE users SET expiration_date = ?, renewal_status = 'None' WHERE business_id = ?",
    [newExpiration, holder.business_id]
  );

  // Best-effort: MySQL is now the source of truth for this date, so a failure
  // to tidy Firestore must not fail the login.
  try {
    await registry.clearRenewal(holder.customer_id);
  } catch (error) {
    console.error('Could not clear renewal flag:', error.message);
  }

  return newExpiration;
}

/**
 * Decides whether `businessId` may sign in today, syncing an approved renewal
 * first when one is waiting (Phase 8).
 */
async function evaluate(businessId) {
  const holder = await findLicenseHolder(businessId);

  // No Admin row at all should not be possible, but locking everyone out on a
  // data oddity is worse than letting them work.
  if (!holder) {
    return { valid: true, expirationDate: null, renewalStatus: 'None' };
  }

  let expiration = toDateString(holder.expiration_date);

  if (isExpired(expiration) && holder.renewal_status === 'Pending') {
    const renewed = await syncApprovedRenewal(holder);
    if (renewed) {
      expiration = renewed;
      holder.renewal_status = 'None';
    }
  }

  return {
    valid: !isExpired(expiration),
    holder,
    customerId: holder.customer_id,
    expirationDate: expiration,
    daysRemaining: daysRemaining(expiration),
    renewalStatus: holder.renewal_status || 'None',
  };
}

module.exports = { findLicenseHolder, syncApprovedRenewal, evaluate };
