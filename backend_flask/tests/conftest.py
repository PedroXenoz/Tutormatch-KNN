import os
import sys
from pathlib import Path


os.environ["DB_NAME"] = "tutormatch_test"
os.environ["JWT_SECRET"] = "phase-two-test-jwt-secret-not-for-production-1234"
os.environ["OTP_PEPPER"] = "phase-two-test-otp-pepper-not-for-production"
os.environ["MAIL_DEV_MODE"] = "true"
os.environ["RECAPTCHA_SITE_KEY"] = ""
os.environ["RECAPTCHA_SECRET_KEY"] = ""
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
