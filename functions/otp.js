const functions = require('firebase-functions');
const admin = require('firebase-admin');
const sgMail = require('@sendgrid/mail');
const bcrypt = require('bcryptjs');

// User provided SendGrid API Key
// TODO: For production security, move this to environment variables:
// firebase functions:config:set sendgrid.key="***REMOVED***"
const SENDGRID_API_KEY = process.env.SENDGRID_API_KEY || "***REMOVED***";

if (SENDGRID_API_KEY) {
    sgMail.setApiKey(SENDGRID_API_KEY);
} else {
    console.warn("SendGrid API Key is missing! Email sending will fail.");
}

const DB = admin.firestore();

/**
 * Generates a 6-digit numeric OTP
 */
function generateOTP() {
    return Math.floor(100000 + Math.random() * 900000).toString();
}

/**
 * Hash the OTP using bcrypt
 */
async function hashOTP(otp) {
    const salt = await bcrypt.genSalt(10);
    return await bcrypt.hash(otp, salt);
}

/**
 * Send OTP via SendGrid
 */
async function sendOTPEmail(email, otp) {
    const userHtmlFooter = `
  <div data-role="module-unsubscribe" class="module" role="module" data-type="unsubscribe" style="color:#444444; font-size:12px; line-height:20px; padding:16px 16px 16px 16px; text-align:Center;" data-muid="4e838cf3-9892-4a6d-94d6-170e474d21e5">
    <p style="font-size:12px; line-height:20px;">
      <a class="Unsubscribe--unsubscribeLink" href="{{{unsubscribe}}}" target="_blank" style="font-family:sans-serif;text-decoration:none;">
        Unsubscribe
      </a>
      -
      <a href="{{{unsubscribe_preferences}}}" target="_blank" class="Unsubscribe--unsubscribePreferences" style="font-family:sans-serif;text-decoration:none;">
        Unsubscribe Preferences
      </a>
    </p>
  </div>
  `;

    const htmlContent = `
    <html>
      <body style="font-family: Arial, sans-serif; color: #333;">
        <div style="padding: 20px;">
          <h2 style="color: #4CAF50;">Verification Code</h2>
          <p>Please use the following code to verify your email address:</p>
          <div style="background: #f4f4f4; padding: 15px; text-align: center; border-radius: 5px; font-size: 24px; letter-spacing: 5px; font-weight: bold; margin: 20px 0;">
            ${otp}
          </div>
          <p>This code will expire in <strong>5 minutes</strong>.</p>
          <p style="font-size: 12px; color: #777;">If you did not request this, please ignore this email.</p>
        </div>
        ${userHtmlFooter}
      </body>
    </html>
  `;

    const msg = {
        to: email,
        from: 'beskijosphjr@gmail.com', // Updated to verified Sender Identity
        subject: 'Your Verification Code',
        text: `Your verification code is: ${otp}`,
        html: htmlContent,
    };

    try {
        await sgMail.send(msg);
        return { success: true };
    } catch (error) {
        console.error('SendGrid Error:', error);
        if (error.response) {
            console.error("SendGrid Error Body:", JSON.stringify(error.response.body, null, 2));
        }
        throw new functions.https.HttpsError('internal', 'Failed to send email.');
    }
}

// -------------------- Public Functions --------------------

/**
 * 1. sendEmailOtp
 * Request Body: { email: string }
 */
exports.sendEmailOtp = functions.https.onCall(async (data, context) => {
    try {
        // Safe logging - prevent circular JSON error
        try {
            console.log("sendEmailOtp raw data:", JSON.stringify(data));
        } catch (e) {
            console.log("sendEmailOtp raw data (non-JSON):", data);
        }

        // Support both direct data object (callable) and raw request
        let email;
        if (data && typeof data === 'object') {
            email = data.email || (data.data && data.data.email);
        }
        if (!email) {
            // Fallback: if data itself is the string
            email = data;
        }

        // Clean string if needed
        if (typeof email === 'string') {
            email = email.trim();
        }

        if (!email || typeof email !== 'string' || !/^\S+@\S+\.\S+$/.test(email)) {
            console.error("Validation failed for email:", email);
            // Log keys to help debug structure
            if (data && typeof data === 'object') {
                try { console.error("Data keys:", Object.keys(data)); } catch (e) { }
            }
            throw new functions.https.HttpsError('invalid-argument', `Invalid email address. Received: '${email}'`);
        }

        // Rate Limiting: Check if OTP was sent recently (e.g., 60s cooldown)
        const otpRef = DB.collection('email_otps').doc(email);
        const doc = await otpRef.get();

        if (doc.exists) {
            const record = doc.data();
            if (record.createdAt) {
                const now = admin.firestore.Timestamp.now().toMillis();
                const lastSent = record.createdAt.toMillis();

                // 60 seconds cooldown
                if (now - lastSent < 60000) {
                    throw new functions.https.HttpsError('resource-exhausted', 'Please wait before requesting another code.');
                }
            }
        }

        const otp = generateOTP();
        const hashedOtp = await hashOTP(otp);
        const expiresAt = admin.firestore.Timestamp.fromMillis(Date.now() + 5 * 60 * 1000); // 5 mins

        // Store securely in Firestore (Backend Only)
        await otpRef.set({
            otpHash: hashedOtp,
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            expiresAt: expiresAt,
            attempts: 0
        });

        // Send Email
        await sendOTPEmail(email, otp);

        return { success: true, message: 'OTP sent successfully' };

    } catch (error) {
        console.error("Critical Error in sendEmailOtp:", error);

        // Re-throw HttpsErrors as is
        // Check if it looks like an HttpsError (has code and httpErrorCode) OR is an instance
        if ((error.code && error.httpErrorCode) || (error.code && error.code.startsWith('functions/')) || error.code === 'invalid-argument' || error.code === 'resource-exhausted' || error instanceof functions.https.HttpsError) {
            throw error;
        }

        // Mask internal errors
        throw new functions.https.HttpsError('internal', 'An internal error occurred.');
    }
});

/**
 * 2. verifyEmailOtp
 * Request Body: { email: string, otp: string }
 */
exports.verifyEmailOtp = functions.https.onCall(async (data, context) => {
    let { email, otp } = data;

    // Handle nested data object if present (common in some call contexts)
    if (!email && data.data) {
        email = data.data.email;
        otp = data.data.otp;
    }

    if (!email || !otp) {
        throw new functions.https.HttpsError('invalid-argument', 'Email and OTP are required.');
    }

    const otpRef = DB.collection('email_otps').doc(email);
    const doc = await otpRef.get();

    if (!doc.exists) {
        throw new functions.https.HttpsError('not-found', 'No OTP request found for this email.');
    }

    const record = doc.data();
    const now = admin.firestore.Timestamp.now();

    // Check Expiry
    if (now > record.expiresAt) {
        throw new functions.https.HttpsError('deadline-exceeded', 'OTP has expired. Please request a new one.');
    }

    // Check Attempts
    if (record.attempts >= 5) {
        throw new functions.https.HttpsError('resource-exhausted', 'Too many failed attempts. Please request a new code.');
    }

    // Verify Hash
    const isValid = await bcrypt.compare(otp, record.otpHash);

    if (!isValid) {
        // Increment attempts
        await otpRef.update({
            attempts: admin.firestore.FieldValue.increment(1)
        });
        throw new functions.https.HttpsError('unauthenticated', 'Invalid OTP.');
    }

    // Success!
    // Delete the OTP record (prevent reuse)
    await otpRef.delete();

    // Mark email as verified
    await DB.collection('verified_emails').doc(email).set({
        verified: true,
        verifiedAt: admin.firestore.FieldValue.serverTimestamp()
    });

    return { verified: true, message: 'Email verified successfully.' };
});
