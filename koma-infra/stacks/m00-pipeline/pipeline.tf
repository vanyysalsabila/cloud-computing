# Identitas pipeline GitHub Actions (Modul 07, dijalankan SEKALI dari laptop dan TIDAK di-destroy
# selama kursus; Modul 08 memakainya lagi). State lokal, seperti m00-pagar.
#
# Tanpa kunci akses: GitHub menerbitkan token OIDC untuk setiap run, AWS memeriksa tanda tangan
# dan isi token (aud, sub), lalu memberi kredensial sementara role koma-<nim>-pipeline selama
# paling lama satu jam. Tidak ada rahasia AWS yang disimpan di GitHub.
terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

variable "nim" {
  type = string
  validation {
    condition     = can(regex("^[0-9]{8,10}$", var.nim))
    error_message = "NIM harus 8-10 digit angka."
  }
}

variable "kelompok" {
  type = string
  validation {
    condition     = can(regex("^k0[0-5]$", var.kelompok))
    error_message = "Kelompok harus k01-k05 (k00 untuk contoh dosen)."
  }
}

variable "region" {
  type    = string
  default = "ap-southeast-2"
}

variable "github_repo" {
  type        = string
  description = "Repo koma-infra Anda di GitHub, berbentuk pemilik/nama (mis. rinaw/koma-infra)"
  validation {
    condition     = can(regex("^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$", var.github_repo))
    error_message = "github_repo berbentuk pemilik/nama, tanpa https://github.com/ dan tanpa *."
  }
}

variable "github_repo_oidc_id" {
  type        = string
  default     = ""
  description = "Opsional: format uniqueness ID klaim sub GitHub OIDC (pemilik@id/repo@id)"
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      kursus       = "komputasi-awan"
      nim          = var.nim
      kelompok     = var.kelompok
      modul        = "m00"
      stack        = "m00-pipeline"
      "managed-by" = "opentofu"
    }
  }
}

data "aws_caller_identity" "saya" {}

locals {
  akun   = data.aws_caller_identity.saya.account_id
  awalan = "koma-${var.nim}-m07"
  oidc_subs = concat(
    [
      "repo:${var.github_repo}:ref:refs/heads/main",
      "repo:${var.github_repo}:pull_request",
    ],
    var.github_repo_oidc_id != "" ? [
      "repo:${var.github_repo_oidc_id}:ref:refs/heads/main",
      "repo:${var.github_repo_oidc_id}:pull_request",
    ] : []
  )
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
  thumbprint_list = [
    "6938fd4d98bab03faadb97b34396831e3780aea1",
    "1c58a3a8518e8759bf075b76b750d4f2df264fcd",
  ]
}

data "aws_iam_policy_document" "pipeline_percaya" {
  statement {
    sid     = "GitHubOIDC"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.oidc_subs
    }
  }
}

resource "aws_iam_role" "pipeline" {
  name                 = "koma-${var.nim}-pipeline"
  max_session_duration = 3600
  assume_role_policy   = data.aws_iam_policy_document.pipeline_percaya.json
}

data "aws_iam_policy_document" "pipeline_m07" {
  statement {
    sid = "StateM07"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
    ]
    resources = [
      "arn:aws:s3:::koma-${var.nim}-tfstate-${local.akun}/m07/*",
    ]
  }

  statement {
    sid       = "DaftarState"
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::koma-${var.nim}-tfstate-${local.akun}"]
  }

  statement {
    sid = "JalurM07"
    actions = [
      "s3:CreateBucket",
      "s3:DeleteBucket",
      "s3:ListBucket",
      "s3:GetBucketLocation",
      "s3:GetBucketPolicy",
      "s3:GetBucketAcl",
      "s3:GetBucketCORS",
      "s3:GetBucketWebsite",
      "s3:GetBucketVersioning",
      "s3:GetAccelerateConfiguration",
      "s3:GetBucketRequestPayment",
      "s3:GetBucketLogging",
      "s3:GetLifecycleConfiguration",
      "s3:PutLifecycleConfiguration",
      "s3:GetReplicationConfiguration",
      "s3:GetEncryptionConfiguration",
      "s3:PutEncryptionConfiguration",
      "s3:GetBucketObjectLockConfiguration",
      "s3:GetBucketTagging",
      "s3:PutBucketTagging",
      "s3:GetBucketPublicAccessBlock",
      "s3:PutBucketPublicAccessBlock",
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:ListBucketVersions",
      "s3:DeleteObjectVersion",
      "sns:CreateTopic",
      "sns:DeleteTopic",
      "sns:GetTopicAttributes",
      "sns:SetTopicAttributes",
      "sns:Subscribe",
      "sns:Unsubscribe",
      "sns:GetSubscriptionAttributes",
      "sns:SetSubscriptionAttributes",
      "sns:ListSubscriptionsByTopic",
      "sns:ListTagsForResource",
      "sns:TagResource",
      "sns:UntagResource",
      "sns:GetDataProtectionPolicy",
      "sns:PutDataProtectionPolicy",
      "sqs:CreateQueue",
      "sqs:DeleteQueue",
      "sqs:GetQueueUrl",
      "sqs:GetQueueAttributes",
      "sqs:SetQueueAttributes",
      "sqs:ListQueueTags",
      "sqs:TagQueue",
      "sqs:UntagQueue",
      "sqs:PurgeQueue",
      "lambda:CreateFunction",
      "lambda:DeleteFunction",
      "lambda:GetFunction",
      "lambda:GetFunctionConfiguration",
      "lambda:GetFunctionCodeSigningConfig",
      "lambda:ListVersionsByFunction",
      "lambda:UpdateFunctionCode",
      "lambda:UpdateFunctionConfiguration",
      "lambda:TagResource",
      "lambda:UntagResource",
      "lambda:ListTags",
      "lambda:GetRuntimeManagementConfig",
      "logs:CreateLogGroup",
      "logs:DeleteLogGroup",
      "logs:PutRetentionPolicy",
      "logs:DeleteRetentionPolicy",
      "logs:TagResource",
      "logs:UntagResource",
      "logs:ListTagsForResource",
      "budgets:ViewBudget",
      "budgets:ModifyBudget",
      "budgets:DescribeBudgetAction",
      "budgets:TagResource",
      "budgets:UntagResource",
      "budgets:ListTagsForResource",
    ]
    resources = [
      "arn:aws:s3:::${local.awalan}-*",
      "arn:aws:s3:::${local.awalan}-*/*",
      "arn:aws:sns:${var.region}:${local.akun}:${local.awalan}-*",
      "arn:aws:sqs:${var.region}:${local.akun}:${local.awalan}-*",
      "arn:aws:lambda:${var.region}:${local.akun}:function:${local.awalan}-*",
      "arn:aws:logs:${var.region}:${local.akun}:log-group:/aws/lambda/${local.awalan}-*",
      "arn:aws:logs:${var.region}:${local.akun}:log-group:/aws/lambda/${local.awalan}-*:*",
      "arn:aws:budgets::${local.akun}:budget/${local.awalan}-*",
    ]
  }

  statement {
    sid = "RoleFungsi"
    actions = [
      "iam:CreateRole",
      "iam:DeleteRole",
      "iam:GetRole",
      "iam:UpdateRole",
      "iam:UpdateAssumeRolePolicy",
      "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies",
      "iam:ListInstanceProfilesForRole",
      "iam:GetRolePolicy",
      "iam:PutRolePolicy",
      "iam:DeleteRolePolicy",
      "iam:TagRole",
      "iam:UntagRole",
    ]
    resources = ["arn:aws:iam::${local.akun}:role/${local.awalan}-*"]
  }

  statement {
    sid       = "SerahkanRoleKeLambda"
    actions   = ["iam:PassRole"]
    resources = ["arn:aws:iam::${local.akun}:role/${local.awalan}-*"]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["lambda.amazonaws.com"]
    }
  }

  statement {
    sid = "PemetaanAntrean"
    actions = [
      "lambda:CreateEventSourceMapping",
      "lambda:DeleteEventSourceMapping",
      "lambda:GetEventSourceMapping",
      "lambda:UpdateEventSourceMapping",
    ]
    resources = ["arn:aws:lambda:${var.region}:${local.akun}:event-source-mapping:*"]
  }

  statement {
    sid = "TagPemetaanAntrean"
    actions = [
      "lambda:TagResource",
      "lambda:UntagResource",
      "lambda:ListTags",
    ]
    resources = ["arn:aws:lambda:${var.region}:${local.akun}:event-source-mapping:*"]
  }

  statement {
    sid = "BacaTanpaBatasResource"
    actions = [
      "logs:DescribeLogGroups",
      "lambda:ListEventSourceMappings",
      "sns:ListSubscriptions",
      "sqs:ListQueues",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "pipeline" {
  name   = "koma-pipeline-m07"
  role   = aws_iam_role.pipeline.id
  policy = data.aws_iam_policy_document.pipeline_m07.json
}

output "role_arn" {
  description = "ARN role OIDC pipeline GitHub Actions"
  value       = aws_iam_role.pipeline.arn
}

output "oidc_provider_arn" {
  description = "ARN provider OIDC GitHub Actions"
  value       = aws_iam_openid_connect_provider.github.arn
}
