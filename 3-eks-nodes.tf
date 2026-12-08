
##############################################
# BLUE AND GREEN WORKER NODE SETTINGS
##############################################

locals {
  # Enable / Disable Node Groups
  enable_blue_worker_nodes  = true
  enable_green_worker_nodes = true

  # BLUE Node Group Scaling
  blue_min_size     = 1
  blue_desired_size = 2
  blue_max_size     = 5

  # GREEN Node Group Scaling
  green_min_size     = 1
  green_desired_size = 2
  green_max_size     = 5
}

##############################################
# EKS Managed Node Group IAM Role
##############################################

resource "aws_iam_role" "nodes" {
  name = "${var.cluster_name}-eks-node-group-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = {
    Name       = "${var.cluster_name}-eks-node-group-role"
    cluster    = var.cluster_name
    created_by = "terraform"
  }
}

##############################################
# CloudWatch Policy for EKS Nodes
##############################################

resource "aws_iam_policy" "amazon-eks-worker-node-cloudwatch-policy" {
  name        = "AmazonEKSWorkerNodeCloudwatchPolicy"
  description = "Allows EKS worker nodes to send logs to CloudWatch"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents",
          "logs:PutRetentionPolicy",
          "logs:DescribeLogStreams"
        ]
        Resource = "*"
      }
    ]
  })
}

##############################################
# CloudWatch Policy Attachment
##############################################

resource "aws_iam_role_policy_attachment" "amazon-eks-worker-node-cloudwatch-policy-attachment" {
  role       = aws_iam_role.nodes.name
  policy_arn = aws_iam_policy.amazon-eks-worker-node-cloudwatch-policy.arn
}

##############################################
# EKS Worker Node Policy
##############################################

resource "aws_iam_role_policy_attachment" "amazon-eks-worker-node-policy" {
  role       = aws_iam_role.nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
}

##############################################
# EKS CNI Policy
##############################################

resource "aws_iam_role_policy_attachment" "amazon-eks-cni-policy" {
  role       = aws_iam_role.nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
}

##############################################
# ECR Read Only Policy
##############################################

resource "aws_iam_role_policy_attachment" "amazon-ec2-container-registry-read-only" {
  role       = aws_iam_role.nodes.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

##############################################
# Secrets Manager Policy
##############################################

resource "aws_iam_policy" "secrets_manager" {
  name        = "de-prod-secrets-manager-policy"
  description = "Allows EKS nodes to read secrets from AWS Secrets Manager"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue",
          "secretsmanager:DescribeSecret",
          "secretsmanager:ListSecrets"
        ]
        Resource = "*"
      }
    ]
  })
}

##############################################
# Secrets Manager Policy Attachment
##############################################

resource "aws_iam_role_policy_attachment" "secrets-manager-policy-attachment" {
  role       = aws_iam_role.nodes.name
  policy_arn = aws_iam_policy.secrets_manager.arn
}

##############################################
# BLUE LAUNCH TEMPLATE
##############################################

# Keeping the original resource address eks_nodes
# to retain compatibility with the existing Terraform state.

resource "aws_launch_template" "eks_nodes" {
  count = local.enable_blue_worker_nodes ? 1 : 0

  name = "${var.cluster_name}-eks-nodes-template"

  key_name = var.ec2_ssh_key

  vpc_security_group_ids = [
    aws_security_group.eks_sg.id
  ]

  tag_specifications {
    resource_type = "instance"

    tags = {
      Name        = "Roboshop-EKS-Blue-Worker-Node"
      cluster     = var.cluster_name
      created_by  = "terraform"
      NodeGroup   = "${var.cluster_name}-blue"
      Environment = "Blue"
    }
  }

  tag_specifications {
    resource_type = "volume"

    tags = {
      Name       = "Roboshop-EKS-Blue-Worker-Node-volume"
      cluster    = var.cluster_name
      created_by = "terraform"
    }
  }

  tags = {
    Name       = "${var.cluster_name}-blue-worker-template"
    created_by = "terraform"
  }
}

##############################################
# GREEN LAUNCH TEMPLATE
##############################################

resource "aws_launch_template" "green_nodes" {
  count = local.enable_green_worker_nodes ? 1 : 0

  name = "${var.cluster_name}-green-worker-template"

  key_name = var.ec2_ssh_key

  vpc_security_group_ids = [
    aws_security_group.eks_sg.id
  ]

  tag_specifications {
    resource_type = "instance"

    tags = {
      Name        = "Roboshop-EKS-Green-Worker-Node"
      cluster     = var.cluster_name
      created_by  = "terraform"
      NodeGroup   = "${var.cluster_name}-green"
      Environment = "Green"
    }
  }

  tag_specifications {
    resource_type = "volume"

    tags = {
      Name       = "Roboshop-EKS-Green-Worker-Node-volume"
      cluster    = var.cluster_name
      created_by = "terraform"
    }
  }

  tags = {
    Name       = "${var.cluster_name}-green-worker-template"
    created_by = "terraform"
  }
}

##############################################
# BLUE EKS MANAGED WORKER NODE GROUP
##############################################

# TRUE  = Create Blue Node Group
# FALSE = Do Not Create Blue Node Group

resource "aws_eks_node_group" "private-nodes" {
  count = local.enable_blue_worker_nodes ? 1 : 0

  cluster_name    = aws_eks_cluster.cluster.name
  version         = var.cluster_version
  node_group_name = "${var.cluster_name}-blue"

  node_role_arn = aws_iam_role.nodes.arn

  subnet_ids = aws_subnet.private[*].id

  capacity_type  = "ON_DEMAND"
  instance_types = ["t3.medium"]

  launch_template {
    id      = aws_launch_template.eks_nodes[0].id
    version = tostring(aws_launch_template.eks_nodes[0].latest_version)
  }

  scaling_config {
    min_size     = local.blue_min_size
    desired_size = local.blue_desired_size
    max_size     = local.blue_max_size
  }

  update_config {
    max_unavailable = 1
  }

  depends_on = [
    aws_iam_role_policy_attachment.amazon-eks-worker-node-policy,
    aws_iam_role_policy_attachment.amazon-eks-cni-policy,
    aws_iam_role_policy_attachment.amazon-ec2-container-registry-read-only,
    aws_iam_role_policy_attachment.amazon-eks-worker-node-cloudwatch-policy-attachment,
    aws_iam_role_policy_attachment.secrets-manager-policy-attachment
  ]

  lifecycle {
    ignore_changes = [
      scaling_config[0].desired_size
    ]
  }

  tags = {
    Name        = "Roboshop-EKS-Blue-Worker-Node"
    cluster     = var.cluster_name
    created_by  = "terraform"
    Environment = "Blue"
  }
}

##############################################
# GREEN EKS MANAGED WORKER NODE GROUP
##############################################

# TRUE  = Create Green Node Group
# FALSE = Do Not Create Green Node Group

resource "aws_eks_node_group" "green" {
  count = local.enable_green_worker_nodes ? 1 : 0

  cluster_name    = aws_eks_cluster.cluster.name
  version         = var.cluster_version
  node_group_name = "${var.cluster_name}-green"

  node_role_arn = aws_iam_role.nodes.arn

  subnet_ids = aws_subnet.private[*].id

  capacity_type  = "SPOT"
  instance_types = ["t3.medium"]

  launch_template {
    id      = aws_launch_template.green_nodes[0].id
    version = tostring(aws_launch_template.green_nodes[0].latest_version)
  }

  scaling_config {
    min_size     = local.green_min_size
    desired_size = local.green_desired_size
    max_size     = local.green_max_size
  }

  update_config {
    max_unavailable = 1
  }

  depends_on = [
    aws_iam_role_policy_attachment.amazon-eks-worker-node-policy,
    aws_iam_role_policy_attachment.amazon-eks-cni-policy,
    aws_iam_role_policy_attachment.amazon-ec2-container-registry-read-only,
    aws_iam_role_policy_attachment.amazon-eks-worker-node-cloudwatch-policy-attachment,
    aws_iam_role_policy_attachment.secrets-manager-policy-attachment
  ]

  lifecycle {
    ignore_changes = [
      scaling_config[0].desired_size
    ]
  }

  tags = {
    Name        = "Roboshop-EKS-Green-Worker-Node"
    cluster     = var.cluster_name
    created_by  = "terraform"
    Environment = "Green"
  }
}

############################################################
# KARPENTER NODE IAM ROLE
############################################################

resource "aws_iam_role" "karpenter_node" {
  name = "${var.cluster_name}-karpenter-node-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = {
    Name       = "${var.cluster_name}-karpenter-node-role"
    cluster    = var.cluster_name
    created_by = "terraform"
  }
}

############################################################
# Karpenter Node - EKS Worker Node Policy
############################################################

resource "aws_iam_role_policy_attachment" "karpenter_node_worker" {
  role       = aws_iam_role.karpenter_node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
}

############################################################
# Karpenter Node - EKS CNI Policy
############################################################

resource "aws_iam_role_policy_attachment" "karpenter_node_cni" {
  role       = aws_iam_role.karpenter_node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
}

############################################################
# Karpenter Node - ECR Read Only
############################################################

resource "aws_iam_role_policy_attachment" "karpenter_node_ecr" {
  role       = aws_iam_role.karpenter_node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

############################################################
# Karpenter Node - SSM Managed Instance Core
############################################################

resource "aws_iam_role_policy_attachment" "karpenter_node_ssm" {
  role       = aws_iam_role.karpenter_node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

############################################################
# Karpenter Node - CloudWatch
############################################################

resource "aws_iam_role_policy_attachment" "karpenter_node_cloudwatch" {
  role       = aws_iam_role.karpenter_node.name
  policy_arn = aws_iam_policy.amazon-eks-worker-node-cloudwatch-policy.arn
}

############################################################
# Karpenter Node - Secrets Manager
############################################################

resource "aws_iam_role_policy_attachment" "karpenter_node_secrets_manager" {
  role       = aws_iam_role.karpenter_node.name
  policy_arn = aws_iam_policy.secrets_manager.arn
}

############################################################
# Karpenter EC2 Instance Profile
############################################################

resource "aws_iam_instance_profile" "karpenter_node" {
  name = "${var.cluster_name}-karpenter-node-instance-profile"
  role = aws_iam_role.karpenter_node.name

  tags = {
    Name       = "${var.cluster_name}-karpenter-node-instance-profile"
    cluster    = var.cluster_name
    created_by = "terraform"
  }

  depends_on = [
    aws_iam_role_policy_attachment.karpenter_node_worker,
    aws_iam_role_policy_attachment.karpenter_node_cni,
    aws_iam_role_policy_attachment.karpenter_node_ecr,
    aws_iam_role_policy_attachment.karpenter_node_ssm,
    aws_iam_role_policy_attachment.karpenter_node_cloudwatch,
    aws_iam_role_policy_attachment.karpenter_node_secrets_manager
  ]
}
